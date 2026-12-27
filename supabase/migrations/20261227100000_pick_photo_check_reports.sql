-- ============================================================================
-- Фото знахідки: перевірка ШІ на телефоні перед публікацією (ADR-018 §18.4, шар 1) і скарги на фото
--   * публічна точка — лише з фото, на якому ШІ бачить гриб (або не впевнений); інакше точка приватна;
--   * скарга стосується тільки фото, з причиною зі списку. Три скарги різних зареєстрованих людей
--     приховують фото від усіх, крім автора. Точка, її статус і бали автора не змінюються.
-- Повернути фото після перевірки людиною (ті самі скарги його вдруге не сховають):
--   UPDATE public.mushroom_picks SET photo_hidden_at = NULL, photo_cleared_at = now() WHERE id = '<точка>';
-- ============================================================================

ALTER TABLE public.mushroom_picks ADD COLUMN IF NOT EXISTS photo_hidden_at TIMESTAMPTZ;
ALTER TABLE public.mushroom_picks ADD COLUMN IF NOT EXISTS photo_cleared_at TIMESTAMPTZ;
COMMENT ON COLUMN public.mushroom_picks.photo_hidden_at IS 'Фото приховано після скарг: бачить лише автор';
COMMENT ON COLUMN public.mushroom_picks.photo_cleared_at IS 'Людина перевірила фото й повернула: скарги до цього часу не рахуються';

CREATE TABLE IF NOT EXISTS public.pick_photo_reports (
  pick_id UUID NOT NULL REFERENCES public.mushroom_picks(id) ON DELETE CASCADE,
  reporter_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL CHECK (reason IN ('not_mushroom', 'not_own', 'person', 'offensive')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (pick_id, reporter_id)
);
CREATE INDEX IF NOT EXISTS pick_photo_reports_reporter_idx ON public.pick_photo_reports (reporter_id, created_at DESC);
ALTER TABLE public.pick_photo_reports ENABLE ROW LEVEL SECURITY; -- політик немає: лише сервер
REVOKE ALL ON public.pick_photo_reports FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.pick_photo_reports TO service_role;

-- Що ШІ побачив на фото: mushroom | unclear | not_mushroom; NULL — фото не перевіряли.
-- Точки до цієї версії мають лише список видів: він є — отже, на фото був гриб.
CREATE OR REPLACE FUNCTION public.pick_photo_check(p_ai_check JSONB)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_ai_check ->> 'subject' IN ('mushroom', 'unclear', 'not_mushroom') THEN p_ai_check ->> 'subject'
    WHEN jsonb_typeof(p_ai_check -> 'top') = 'array' AND p_ai_check -> 'top' <> '[]'::jsonb THEN 'mushroom'
  END;
$$;

-- ─── Скарга на фото ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.report_pick_photo(p_user_id UUID, p_region_id INT, p_pick_id UUID, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pick public.mushroom_picks;
  v_votes INT;
  c_votes_to_hide CONSTANT INT := 3;
  c_reports_a_day CONSTANT INT := 10;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user_id AND NOT coalesce(a.is_anonymous, false)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'registration_required', 'message', 'Скарги доступні після входу в акаунт');
  END IF;

  -- Скаржитися можна лише на те, що людина бачить: публічна точка своєї області (як у get_pick_card).
  SELECT p.* INTO v_pick FROM public.mushroom_picks p
  WHERE p.id = p_pick_id AND p.deleted_at IS NULL
    AND (p.user_id = p_user_id OR (
      p.pick_type = 'public' AND p.verification_status <> 'rejected' AND EXISTS (
        SELECT 1 FROM public.regions r
        WHERE r.id = p_region_id AND extensions.ST_Intersects(r.polygon, p.display_geom::extensions.geometry))))
  FOR UPDATE; -- скарги на одне фото — по черзі
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'pick_not_found', 'message', 'Точку не знайдено');
  END IF;
  IF v_pick.user_id = p_user_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'own_pick', 'message', 'Це ваша точка — її можна видалити');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.pick_photo_reports WHERE pick_id = p_pick_id AND reporter_id = p_user_id) THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('photo-report:' || p_user_id::TEXT, 0));
    IF (SELECT count(*) FROM public.pick_photo_reports
        WHERE reporter_id = p_user_id AND created_at > now() - INTERVAL '24 hours') >= c_reports_a_day THEN
      RETURN jsonb_build_object('ok', false, 'code', 'report_limit_reached', 'message',
        format('Дякуємо! За добу можна надіслати %s скарг — решту надішліть завтра', c_reports_a_day));
    END IF;
    INSERT INTO public.pick_photo_reports (pick_id, reporter_id, reason) VALUES (p_pick_id, p_user_id, p_reason);
  END IF;

  IF v_pick.photo_hidden_at IS NULL THEN
    SELECT count(*) INTO v_votes
    FROM public.pick_photo_reports r
    JOIN auth.users a ON a.id = r.reporter_id AND NOT coalesce(a.is_anonymous, false)
    WHERE r.pick_id = p_pick_id AND r.created_at > coalesce(v_pick.photo_cleared_at, '-infinity');
    IF v_votes >= c_votes_to_hide THEN
      UPDATE public.mushroom_picks SET photo_hidden_at = now() WHERE id = p_pick_id
      RETURNING photo_hidden_at INTO v_pick.photo_hidden_at;
    END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'hidden', v_pick.photo_hidden_at IS NOT NULL);
END;
$$;

-- ─── Зміна точки: публікація — лише з перевіреним фото ─────────────────────
DROP FUNCTION IF EXISTS public.update_pick(UUID, UUID, TEXT, BOOLEAN, TEXT, DOUBLE PRECISION, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION public.update_pick(
  p_user_id UUID,
  p_pick_id UUID,
  p_visibility TEXT DEFAULT NULL,
  p_set_description BOOLEAN DEFAULT false,
  p_description TEXT DEFAULT NULL,
  p_display_lat DOUBLE PRECISION DEFAULT NULL,
  p_display_lng DOUBLE PRECISION DEFAULT NULL,
  p_ai_check JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pick public.mushroom_picks;
  v_count INT;
  v_limit RECORD;
  v_ai JSONB;
  v_check TEXT;
  c_private_at_once CONSTANT INT := 5;
BEGIN
  -- те саме блокування, що й у create_pick: ліміти рахуються без гонок
  PERFORM pg_advisory_xact_lock(hashtextextended('create_pick:' || p_user_id::TEXT, 0));

  SELECT * INTO v_pick FROM public.mushroom_picks
  WHERE id = p_pick_id AND user_id = p_user_id AND deleted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'pick_not_found', 'message', 'Точку не знайдено');
  END IF;

  IF p_visibility IS NOT NULL AND p_visibility NOT IN ('private', 'public') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'validation_error', 'message', 'Видимість точки — private або public');
  END IF;

  IF p_visibility = 'public' AND v_pick.pick_type <> 'public' THEN
    IF v_pick.species_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'species_required', 'message',
        'Щоб зробити точку публічною, у неї має бути вид. «Не знаю» — лише для приватних точок.');
    END IF;
    -- Фото перевіряє ШІ на телефоні (ADR-018 §18.4): без перевірки або «не гриб» точка лишається приватною.
    v_ai := coalesce(v_pick.ai_check, '{}'::jsonb) || coalesce(p_ai_check, '{}'::jsonb);
    v_check := public.pick_photo_check(v_ai);
    IF v_check IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'photo_check_required', 'message',
        'Щоб опублікувати точку, ШІ на телефоні має перевірити фото. Завантажте ШІ у «Розпізнати» в останній версії застосунку.');
    END IF;
    IF v_check = 'not_mushroom' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'photo_not_mushroom', 'message',
        'На фото не видно гриба, тому точка лишається приватною.');
    END IF;
    IF p_display_lat IS NULL OR p_display_lng IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'validation_error', 'message', 'Немає зсунутого місця для публічної точки');
    END IF;
    SELECT * INTO v_limit FROM public.can_create_pick(p_user_id, 'public');
    IF NOT v_limit.allowed THEN
      RETURN jsonb_build_object('ok', false, 'code', v_limit.code, 'message', v_limit.message);
    END IF;
    UPDATE public.mushroom_picks SET
      pick_type = 'public',
      ai_check = v_ai,
      twin_alert = coalesce((v_ai ->> 'twin_alert')::BOOLEAN, v_pick.twin_alert),
      display_geom = extensions.ST_SetSRID(extensions.ST_MakePoint(p_display_lng, p_display_lat), 4326)::extensions.geography
    WHERE id = v_pick.id;
  ELSIF p_visibility = 'private' AND v_pick.pick_type <> 'private' THEN
    SELECT count(*) INTO v_count FROM public.mushroom_picks p
    WHERE p.user_id = p_user_id AND p.pick_type = 'private' AND p.deleted_at IS NULL;
    IF v_count >= c_private_at_once THEN
      RETURN jsonb_build_object('ok', false, 'code', 'private_limit_reached', 'message',
        format('У вас %s з %s приватних точок — видаліть одну, щоб сховати цю.', v_count, c_private_at_once));
    END IF;
    UPDATE public.mushroom_picks SET pick_type = 'private', display_geom = NULL WHERE id = v_pick.id;
  END IF;

  IF p_set_description THEN
    UPDATE public.mushroom_picks SET description = p_description WHERE id = v_pick.id;
  END IF;

  SELECT * INTO v_pick FROM public.mushroom_picks WHERE id = p_pick_id;
  RETURN jsonb_build_object('ok', true, 'pick', jsonb_build_object(
    'id', v_pick.id, 'pick_type', v_pick.pick_type, 'verification_status', v_pick.verification_status,
    'description', v_pick.description
  ));
END;
$$;

-- ─── Картка: приховане фото, позначка перевірки ────────────────────────────
CREATE OR REPLACE FUNCTION public.get_pick_card(p_user_id UUID, p_region_id INT, p_pick_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id', s.id,
    'lat', extensions.ST_Y(s.place),
    'lng', extensions.ST_X(s.place),
    'is_exact', s.is_mine OR s.from_handle IS NOT NULL,
    'is_mine', s.is_mine,
    'pick_type', s.pick_type,
    'verification_status', s.verification_status,
    'species_id', s.species_id,
    'name_ua', c.name_ua,
    'description', s.description,
    -- Приховане після скарг фото бачить лише автор.
    'photo_path', CASE WHEN s.is_mine OR s.photo_hidden_at IS NULL THEN s.photo_url END,
    'photo_hidden', s.photo_hidden_at IS NOT NULL,
    'photo_reported_by_me', EXISTS (SELECT 1 FROM public.pick_photo_reports pr
                                    WHERE pr.pick_id = s.id AND pr.reporter_id = p_user_id),
    'photo_check', public.pick_photo_check(s.ai_check),
    'species_match', (s.ai_check ->> 'match')::BOOLEAN,
    'taken_at', COALESCE(s.captured_at, s.created_at),
    'twin_alert', s.twin_alert,
    'confirmations', (SELECT count(*) FROM public.pick_confirmations pc WHERE pc.pick_id = s.id AND pc.counted),
    'last_confirmed_at', (SELECT max(pc.created_at) FROM public.pick_confirmations pc WHERE pc.pick_id = s.id AND pc.counted),
    'confirmed_by_me', EXISTS (SELECT 1 FROM public.pick_confirmations pc
                               WHERE pc.pick_id = s.id AND pc.counted AND pc.confirmer_id = p_user_id),
    'shared_from', s.from_handle,
    'shared_with', CASE WHEN s.is_mine AND s.pick_type = 'private'
                        THEN public.pick_share_list(p_user_id, s.id) END
  )
  FROM (
    SELECT p.*,
      (p.user_id = p_user_id) AS is_mine,
      sh.from_handle,
      CASE WHEN p.user_id = p_user_id OR sh.from_handle IS NOT NULL THEN p.geom ELSE p.display_geom END
        ::extensions.geometry AS place
    FROM public.mushroom_picks p
    LEFT JOIN LATERAL (
      SELECT u.handle AS from_handle
      FROM public.point_shares ps JOIN public.users u ON u.id = ps.owner_id
      WHERE ps.pick_id = p.id AND ps.recipient_id = p_user_id AND ps.revoked_at IS NULL
        AND p.pick_type = 'private' AND public.are_friends(ps.owner_id, ps.recipient_id)
      LIMIT 1
    ) sh ON true
    WHERE p.id = p_pick_id AND p.deleted_at IS NULL
  ) s
  LEFT JOIN public.mushroom_catalog c ON c.id = s.species_id
  WHERE s.place IS NOT NULL
    AND (
      s.is_mine
      OR s.from_handle IS NOT NULL
      OR (
        s.pick_type = 'public'
        AND s.verification_status <> 'rejected'
        AND EXISTS (
          SELECT 1 FROM public.regions r
          WHERE r.id = p_region_id AND extensions.ST_Intersects(r.polygon, s.place)
        )
      )
    );
$$;

-- ─── Експорт моїх даних: + скарги на фото ──────────────────────────────────
CREATE OR REPLACE FUNCTION public.export_user_data(p_user_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH me AS (SELECT * FROM public.users WHERE id = p_user_id)
  SELECT jsonb_build_object(
    'format_version', 2,
    'exported_at', now(),

    'profile', (
      SELECT jsonb_build_object(
        'id', u.id,
        'name', u.name,
        'handle', u.handle,
        'email', u.email,
        'avatar', u.avatar,
        'rating', u.rating,
        'verified_picks', u.total_verified_picks,
        'home_region', r.slug,
        'knowledge_certified_at', u.knowledge_certified_at,
        'curriculum_version', u.curriculum_version,
        'created_at', u.created_at,
        'updated_at', u.updated_at
      )
      FROM me u LEFT JOIN public.regions r ON r.id = u.home_region_id
    ),

    'consents', coalesce((
      SELECT jsonb_agg(jsonb_build_object('doc', c.doc, 'version', c.version, 'accepted_at', c.accepted_at)
        ORDER BY c.accepted_at)
      FROM public.user_consents c WHERE c.user_id = p_user_id
    ), '[]'::jsonb),

    'region_changes', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'from', ro.slug, 'to', rn.slug, 'source', l.source, 'changed_at', l.changed_at,
          'device_fingerprint', l.device_fingerprint)
        ORDER BY l.changed_at)
      FROM public.region_change_log l
      LEFT JOIN public.regions ro ON ro.id = l.old_region_id
      LEFT JOIN public.regions rn ON rn.id = l.new_region_id
      WHERE l.user_id = p_user_id
    ), '[]'::jsonb),

    'picks', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'id', p.id,
          'visibility', p.pick_type,
          'species_id', p.species_id,
          'mushroom_type', p.mushroom_type,
          'description', p.description,
          'lat', extensions.ST_Y(p.geom::extensions.geometry),
          'lng', extensions.ST_X(p.geom::extensions.geometry),
          'shown_lat', CASE WHEN p.display_geom IS NULL THEN NULL ELSE extensions.ST_Y(p.display_geom::extensions.geometry) END,
          'shown_lng', CASE WHEN p.display_geom IS NULL THEN NULL ELSE extensions.ST_X(p.display_geom::extensions.geometry) END,
          'forest_type', p.forest_type,
          'verification_status', p.verification_status,
          'photo_path', p.photo_url,
          'captured_at', p.captured_at,
          'created_at', p.created_at,
          'deleted_at', p.deleted_at)
        ORDER BY p.created_at)
      FROM public.mushroom_picks p WHERE p.user_id = p_user_id
    ), '[]'::jsonb),

    'rating_events', coalesce((
      SELECT jsonb_agg(jsonb_build_object('delta', e.delta, 'reason', e.reason, 'pick_id', e.pick_id,
          'created_at', e.created_at) ORDER BY e.created_at)
      FROM public.rating_events e WHERE e.user_id = p_user_id
    ), '[]'::jsonb),

    'trophies', coalesce((
      SELECT jsonb_agg(jsonb_build_object('trophy_id', t.trophy_id, 'earned_at', t.earned_at) ORDER BY t.earned_at)
      FROM public.user_trophies t WHERE t.user_id = p_user_id
    ), '[]'::jsonb),

    'analysis_areas', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'id', a.id,
          'slot', a.slot,
          'label', a.label,
          'lat', extensions.ST_Y(a.center::extensions.geometry),
          'lng', extensions.ST_X(a.center::extensions.geometry),
          'size_km', a.size_km,
          'region', r.slug,
          'forest_override', a.forest_override,
          'created_at', a.created_at,
          'last_analyzed_at', a.last_analyzed_at,
          'history', coalesce((
            SELECT jsonb_agg(jsonb_build_object('day', h.day, 'species', to_jsonb(h.species)) ORDER BY h.day)
            FROM public.analysis_history h WHERE h.area_id = a.id AND h.user_id = p_user_id
          ), '[]'::jsonb))
        ORDER BY a.slot)
      FROM public.analysis_areas a LEFT JOIN public.regions r ON r.id = a.region_id
      WHERE a.user_id = p_user_id
    ), '[]'::jsonb),

    'friends', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'handle', o.handle,
          'name', o.name,
          'status', f.status,
          'requested_by_me', f.requested_by = p_user_id,
          'created_at', f.created_at,
          'responded_at', f.responded_at)
        ORDER BY f.created_at)
      FROM public.friendships f
      JOIN public.users o ON o.id = CASE WHEN f.user_a = p_user_id THEN f.user_b ELSE f.user_a END
      WHERE (f.user_a = p_user_id OR f.user_b = p_user_id)
        AND (f.blocked_by IS NULL OR f.blocked_by = p_user_id)
    ), '[]'::jsonb),

    'guardian_links', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'role', CASE WHEN g.owner_id = p_user_id THEN 'my_guardian' ELSE 'i_guard' END,
          'handle', o.handle,
          'name', o.name,
          'status', g.status,
          'created_at', g.created_at,
          'responded_at', g.responded_at)
        ORDER BY g.created_at)
      FROM public.guardian_links g
      JOIN public.users o ON o.id = CASE WHEN g.owner_id = p_user_id THEN g.guardian_id ELSE g.owner_id END
      WHERE g.owner_id = p_user_id OR g.guardian_id = p_user_id
    ), '[]'::jsonb),

    'hikes', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'id', h.id,
          'status', h.status,
          'route', h.route,
          'started_at', h.started_at,
          'expected_return', h.expected_return,
          'closed_at', h.closed_at,
          'closed_reason', h.closed_reason,
          'sos_at', h.sos_at,
          'walked_m', h.walked_m,
          'guardians', coalesce((
            SELECT jsonb_agg(o.handle ORDER BY o.handle)
            FROM public.hike_guardians hg JOIN public.users o ON o.id = hg.guardian_id
            WHERE hg.hike_id = h.id
          ), '[]'::jsonb),
          'track', coalesce((
            SELECT jsonb_agg(jsonb_build_object('lat', pt.lat, 'lng', pt.lng, 'accuracy', pt.accuracy,
                'recorded_at', pt.recorded_at) ORDER BY pt.recorded_at)
            FROM public.hike_points pt WHERE pt.hike_id = h.id
          ), '[]'::jsonb))
        ORDER BY h.started_at)
      FROM public.hikes h WHERE h.owner_id = p_user_id
    ), '[]'::jsonb),

    -- Наглядач v0 (до ADR-022): сесії ще можуть зберігатися
    'legacy_guardian_sessions', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'id', s.id,
          'status', s.status,
          'started_at', s.started_at,
          'expected_return', s.expected_return,
          'closed_at', s.closed_at,
          'sos_activated_at', s.sos_activated_at,
          'track', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'lat', extensions.ST_Y(t.coords::extensions.geometry),
                'lng', extensions.ST_X(t.coords::extensions.geometry),
                'recorded_at', t.recorded_at) ORDER BY t.recorded_at)
            FROM public.guardian_track t WHERE t.session_id = s.id
          ), '[]'::jsonb))
        ORDER BY s.created_at)
      FROM public.guardian_sessions s WHERE s.user_id = p_user_id
    ), '[]'::jsonb),

    'devices', coalesce((
      SELECT jsonb_agg(d ORDER BY d->>'updated_at')
      FROM (
        SELECT jsonb_build_object('kind', 'push', 'platform', pd.platform, 'wave_alerts', pd.wave_alerts,
          'updated_at', pd.updated_at) AS d
        FROM public.push_devices pd WHERE pd.user_id = p_user_id
        UNION ALL
        SELECT jsonb_build_object('kind', 'friends_push', 'platform', ut.platform, 'updated_at', ut.last_seen_at,
          'revoked_at', ut.revoked_at)
        FROM public.user_push_tokens ut WHERE ut.user_id = p_user_id
      ) x
    ), '[]'::jsonb),

    'telegram_linked_at', (SELECT gt.linked_at FROM public.guardian_telegram gt WHERE gt.user_id = p_user_id),

    -- B3.11: відгуки «Знайшли?» (місце походу не зберігається — його немає й тут)
    'trip_feedback', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'trip_day', f.trip_day, 'source', f.source, 'answer', f.answer,
          'predicted_level', f.predicted_level, 'predicted_species', f.predicted_species,
          'points', f.points, 'points_reason', f.points_reason, 'created_at', f.created_at)
        ORDER BY f.created_at)
      FROM public.trip_feedback f WHERE f.user_id = p_user_id
    ), '[]'::jsonb),
    'feedback_trust', (SELECT u.feedback_trust FROM me u),

    -- B3.8: підтвердження чужих точок своєю знахідкою (без координат чужої точки)
    'pick_confirmations', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'reply_pick_id', c.reply_pick_id, 'counted', c.counted, 'reason', c.reason, 'created_at', c.created_at)
        ORDER BY c.created_at)
      FROM public.pick_confirmations c WHERE c.confirmer_id = p_user_id
    ), '[]'::jsonb),
    -- скільки разів інші підтвердили ваші точки (лише кількість і дати, без імен)
    'my_picks_confirmed', coalesce((
      SELECT jsonb_agg(jsonb_build_object('pick_id', c.pick_id, 'created_at', c.created_at) ORDER BY c.created_at)
      FROM public.pick_confirmations c WHERE c.author_id = p_user_id AND c.counted
    ), '[]'::jsonb),

    'reports_sent', coalesce((
      SELECT jsonb_agg(jsonb_build_object('about', o.handle, 'reason', ur.reason, 'comment', ur.comment,
          'created_at', ur.created_at) ORDER BY ur.created_at)
      FROM public.user_reports ur LEFT JOIN public.users o ON o.id = ur.target_id
      WHERE ur.reporter_id = p_user_id
    ), '[]'::jsonb),

    -- B3.11: що показував прогноз для ваших ділянок (центр ділянки — ваш, тому тут)
    'forecast_views', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
          'area_id', v.area_id, 'viewed_on', v.viewed_on,
          'lat', extensions.ST_Y(v.center::extensions.geometry),
          'lng', extensions.ST_X(v.center::extensions.geometry),
          'size_km', v.size_km, 'title', v.title, 'days', v.days)
        ORDER BY v.viewed_on)
      FROM public.forecast_views v WHERE v.user_id = p_user_id
    ), '[]'::jsonb),

    -- B3.10: тести знань
    'quiz', jsonb_build_object(
      'results', coalesce((
        SELECT jsonb_agg(jsonb_build_object('module_id', q.module_id, 'best_percent', q.best_percent,
            'points_awarded', q.points_awarded, 'passed_at', q.passed_at) ORDER BY q.passed_at)
        FROM public.quiz_results q WHERE q.user_id = p_user_id
      ), '[]'::jsonb),
      'attempts', coalesce((
        SELECT jsonb_agg(jsonb_build_object('module_id', a.module_id, 'practice', a.practice,
            'started_at', a.started_at, 'submitted_at', a.submitted_at, 'correct', a.correct, 'total', a.total,
            'passed', a.passed) ORDER BY a.started_at)
        FROM public.quiz_attempts a WHERE a.user_id = p_user_id
      ), '[]'::jsonb),
      'question_reports', coalesce((
        SELECT jsonb_agg(jsonb_build_object('question_id', r.question_id, 'comment', r.comment,
            'created_at', r.created_at) ORDER BY r.created_at)
        FROM public.quiz_reports r WHERE r.user_id = p_user_id
      ), '[]'::jsonb)
    ),

    -- Скарги на фото точок
    'photo_reports', coalesce((
      SELECT jsonb_agg(jsonb_build_object('pick_id', r.pick_id, 'reason', r.reason, 'created_at', r.created_at)
        ORDER BY r.created_at)
      FROM public.pick_photo_reports r WHERE r.reporter_id = p_user_id
    ), '[]'::jsonb),

    -- B9.4: точки, якими ви поділились і якими поділились з вами (друзі — за ніком)
    'point_shares', jsonb_build_object(
      'shared_by_me', coalesce((
        SELECT jsonb_agg(jsonb_build_object('pick_id', s.pick_id, 'with', o.handle, 'created_at', s.created_at,
            'revoked_at', s.revoked_at) ORDER BY s.created_at)
        FROM public.point_shares s LEFT JOIN public.users o ON o.id = s.recipient_id
        WHERE s.owner_id = p_user_id
      ), '[]'::jsonb),
      'shared_with_me', coalesce((
        SELECT jsonb_agg(jsonb_build_object('pick_id', s.pick_id, 'from', o.handle, 'created_at', s.created_at,
            'revoked_at', s.revoked_at) ORDER BY s.created_at)
        FROM public.point_shares s LEFT JOIN public.users o ON o.id = s.owner_id
        WHERE s.recipient_id = p_user_id
      ), '[]'::jsonb)
    ),

    -- B9.5: запрошення (інші люди — лише за ніком)
    'referral', jsonb_build_object(
      'my_code', (SELECT rc.code FROM public.referral_codes rc WHERE rc.user_id = p_user_id),
      'invited_by', (
        SELECT jsonb_build_object('handle', o.handle, 'redeemed_at', rf.created_at)
        FROM public.referrals rf LEFT JOIN public.users o ON o.id = rf.inviter_id
        WHERE rf.invitee_id = p_user_id
      ),
      'invited', coalesce((
        SELECT jsonb_agg(jsonb_build_object('handle', o.handle, 'redeemed_at', rf.created_at,
            'rewarded_at', rf.rewarded_at) ORDER BY rf.created_at)
        FROM public.referrals rf LEFT JOIN public.users o ON o.id = rf.invitee_id
        WHERE rf.inviter_id = p_user_id
      ), '[]'::jsonb)
    ),

    -- B9.6: «спори» — баланс, журнал, заявки ланцюжків, магазин. Заявки за запрошення — без id іншої людини.
    'spores', jsonb_build_object(
      'balance', (SELECT u.spores FROM me u),
      'ledger', coalesce((
        SELECT jsonb_agg(jsonb_build_object('delta', e.delta, 'reason', e.reason,
            'ref', CASE WHEN e.reason = 'referral' THEN NULL ELSE e.ref END, 'created_at', e.created_at)
          ORDER BY e.created_at, e.id)
        FROM public.spores_ledger e WHERE e.user_id = p_user_id
      ), '[]'::jsonb),
      'claims', coalesce((
        SELECT jsonb_agg(jsonb_build_object('kind', c.kind,
            'ref', CASE WHEN c.kind = 'referral' THEN NULL ELSE c.ref END,
            'status', c.status, 'reason', c.reason, 'amount', c.amount, 'event_at', c.event_at,
            'eligible_at', c.eligible_at, 'decided_at', c.decided_at)
          ORDER BY c.event_at, c.id)
        FROM public.reward_claims c WHERE c.user_id = p_user_id
      ), '[]'::jsonb),
      'shop_items', coalesce((
        SELECT jsonb_agg(jsonb_build_object('item_id', ui.item_id, 'title', si.title, 'price', ui.price,
            'bought_at', ui.bought_at,
            'equipped', EXISTS (SELECT 1 FROM public.user_equipped ue WHERE ue.user_id = p_user_id AND ue.item_id = ui.item_id))
          ORDER BY ui.bought_at)
        FROM public.user_items ui JOIN public.shop_items si ON si.id = ui.item_id
        WHERE ui.user_id = p_user_id
      ), '[]'::jsonb)
    )
  )
  WHERE EXISTS (SELECT 1 FROM me);
$$;

DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'pick_photo_check(jsonb)', 'report_pick_photo(uuid, integer, uuid, text)',
    'update_pick(uuid, uuid, text, boolean, text, double precision, double precision, jsonb)',
    'get_pick_card(uuid, integer, uuid)', 'export_user_data(uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', f);
  END LOOP;
END $$;
