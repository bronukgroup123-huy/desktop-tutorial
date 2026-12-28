-- B6.3 stage 1: server-owned Pro state. No purchase endpoint, no seeded grants.
CREATE TABLE public.entitlements (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  source text NOT NULL CHECK (source IN ('revenuecat', 'support')),
  state text NOT NULL CHECK (state IN ('pending', 'active', 'grace_period', 'account_hold', 'paused', 'expired', 'refunded', 'revoked')),
  valid_until timestamptz,
  will_renew boolean NOT NULL DEFAULT false,
  store text,
  product_id text,
  environment text NOT NULL CHECK (environment IN ('production', 'sandbox')),
  last_reconciled_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (user_id, source),
  CHECK (state NOT IN ('active', 'grace_period') OR (valid_until IS NOT NULL AND isfinite(valid_until)))
);
ALTER TABLE public.entitlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.entitlements FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.entitlements TO service_role;

-- Do not store webhook bodies, receipts, purchase tokens or user identifiers.
CREATE TABLE public.billing_events (
  event_id text PRIMARY KEY,
  event_type text NOT NULL,
  environment text NOT NULL CHECK (environment IN ('production', 'sandbox', 'unknown')),
  event_at timestamptz,
  processed_at timestamptz,
  result text NOT NULL CHECK (result IN ('pending', 'processed', 'failed', 'ignored')),
  error_code text
);
ALTER TABLE public.billing_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.billing_events FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.billing_events TO service_role;

-- Single authority: only implemented features, DB clock, registration checked in auth.users.
-- Sandbox never grants production rights in stage 1. No grants are created here.
CREATE FUNCTION public.get_pro_features(p_user_id uuid)
RETURNS text[]
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM public.users u
    JOIN auth.users a ON a.id = u.id
    WHERE u.id = p_user_id AND NOT coalesce(a.is_anonymous, false)
      AND a.deleted_at IS NULL
      AND (public.level_of(u.rating, u.knowledge_certified_at IS NOT NULL) = 'master'
        OR EXISTS (
          SELECT 1 FROM public.entitlements e
          WHERE e.user_id = u.id AND e.environment = 'production'
            AND e.state IN ('active', 'grace_period')
            AND e.valid_until > clock_timestamp()
        ))
  ) THEN ARRAY['analysis_pro','forecast_extended','week_animation','wave_alerts',
                 'guardians_3','region_change_once','picks_pro_limit']::text[]
    ELSE ARRAY[]::text[] END;
$$;
REVOKE ALL ON FUNCTION public.get_pro_features(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_pro_features(uuid) TO service_role;

-- The Pro region change is atomic and rechecks access after locking the profile.
CREATE FUNCTION public.apply_pro_region_change(p_user_id uuid, p_old_region_id int, p_new_region_id int)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_old int;
BEGIN
  SELECT home_region_id INTO v_old FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR v_old IS NULL OR v_old IS DISTINCT FROM p_old_region_id
     OR p_new_region_id IS NULL OR p_new_region_id = v_old THEN RETURN false; END IF;
  IF NOT ('region_change_once' = ANY(public.get_pro_features(p_user_id)))
     OR EXISTS (SELECT 1 FROM public.region_change_log WHERE user_id = p_user_id AND source = 'pro')
    THEN RETURN false; END IF;
  UPDATE public.users SET home_region_id = p_new_region_id WHERE id = p_user_id;
  INSERT INTO public.region_change_log(user_id, old_region_id, new_region_id, source, changed_at)
    VALUES (p_user_id, v_old, p_new_region_id, 'pro', clock_timestamp());
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.apply_pro_region_change(uuid,int,int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_pro_region_change(uuid,int,int) TO service_role;


-- Existing RPC contracts remain backward compatible; apply limits inside database writes.
CREATE OR REPLACE FUNCTION public.can_create_pick(p_user_id UUID, p_visibility TEXT)
RETURNS TABLE (allowed BOOLEAN, code TEXT, message TEXT)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_level TEXT;
  v_count INT;
  v_week_limit INT;
  c_private_at_once INT;
  c_private_new_week CONSTANT INT := 10;  -- нових приватних за 7 днів
BEGIN
  IF p_visibility IS NULL OR p_visibility NOT IN ('private', 'public') THEN
    RETURN QUERY SELECT false, 'validation_error'::TEXT, 'Видимість точки — private або public'::TEXT;
    RETURN;
  END IF;

  IF p_visibility = 'public' THEN
    SELECT public.level_of(u.rating, u.knowledge_certified_at IS NOT NULL) INTO v_level
    FROM public.users u WHERE u.id = p_user_id;
    v_week_limit := CASE coalesce(v_level, 'traveler')
      WHEN 'forester' THEN 7 WHEN 'keeper' THEN 15 WHEN 'master' THEN 15 ELSE 0 END;
    IF v_week_limit = 0 THEN
      RETURN QUERY SELECT false, 'level_required'::TEXT,
        'Публічні точки — з рівня «Лісовик». Поки що зробіть приватний тук-тук.'::TEXT;
      RETURN;
    END IF;
    -- за датою публікації; рахуються й видалені та знову сховані
    SELECT count(*) INTO v_count FROM public.mushroom_picks p
    WHERE p.user_id = p_user_id AND p.published_at > now() - INTERVAL '7 days';
    IF v_count >= v_week_limit THEN
      RETURN QUERY SELECT false, 'weekly_limit_reached'::TEXT,
        format('Ліміт — %s публічних точок за 7 днів. Спробуйте пізніше або зробіть приватний тук-тук.', v_week_limit);
      RETURN;
    END IF;
    RETURN QUERY SELECT true, NULL::TEXT, NULL::TEXT;
    RETURN;
  END IF;

  c_private_at_once := CASE WHEN 'picks_pro_limit' = ANY(public.get_pro_features(p_user_id)) THEN 15 ELSE 5 END;
  SELECT count(*) INTO v_count FROM public.mushroom_picks p
  WHERE p.user_id = p_user_id AND p.pick_type = 'private' AND p.deleted_at IS NULL;
  IF v_count >= c_private_at_once THEN
    RETURN QUERY SELECT false, 'private_limit_reached'::TEXT,
      format('У вас %s з %s приватних точок — видаліть одну, щоб додати нову.', v_count, c_private_at_once);
    RETURN;
  END IF;

  SELECT count(*) INTO v_count FROM public.mushroom_picks p
  WHERE p.user_id = p_user_id AND p.pick_type = 'private' AND p.created_at > now() - INTERVAL '7 days';
  IF v_count >= c_private_new_week THEN
    RETURN QUERY SELECT false, 'weekly_limit_reached'::TEXT,
      format('Ліміт — %s нових приватних точок за 7 днів. Спробуйте пізніше.', c_private_new_week);
    RETURN;
  END IF;

  RETURN QUERY SELECT true, NULL::TEXT, NULL::TEXT;
END;
$$;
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
  c_private_at_once INT;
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
    c_private_at_once := CASE WHEN 'picks_pro_limit' = ANY(public.get_pro_features(p_user_id)) THEN 15 ELSE 5 END;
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
CREATE OR REPLACE FUNCTION public.create_analysis_area(
  p_user_id UUID,
  p_max_slots INT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_size_km INT,
  p_region_id INT
)
RETURNS TABLE (id UUID, slot SMALLINT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
#variable_conflict use_column
DECLARE
  s INT;
  new_id UUID;
  v_pro boolean;
BEGIN
  v_pro := 'analysis_pro' = ANY(public.get_pro_features(p_user_id));
  IF p_size_km = 10 AND NOT v_pro THEN RETURN; END IF;
  FOR s IN 1..LEAST(GREATEST(p_max_slots, 0), CASE WHEN v_pro THEN 3 ELSE 1 END) LOOP
    INSERT INTO public.analysis_areas (user_id, slot, center, size_km, region_id)
    VALUES (
      p_user_id, s,
      extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography,
      p_size_km, p_region_id
    )
    ON CONFLICT ON CONSTRAINT analysis_areas_user_id_slot_key DO NOTHING
    RETURNING analysis_areas.id INTO new_id;
    IF new_id IS NOT NULL THEN
      id := new_id;
      slot := s;
      RETURN NEXT;
      RETURN;
    END IF;
  END LOOP;
  RETURN;
END;
$$;
CREATE OR REPLACE FUNCTION public.consume_analysis(p_user_id UUID, p_slot INT, p_limit INT)
RETURNS INT
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH rights AS (SELECT 'analysis_pro' = ANY(public.get_pro_features(p_user_id)) AS pro)
  INSERT INTO public.analysis_usage AS u (user_id, slot, day, count)
  SELECT p_user_id, p_slot, (now() AT TIME ZONE 'Europe/Kyiv')::date, 1
  FROM rights
  WHERE p_limit >= 1 AND (p_slot = 1 OR rights.pro)
  ON CONFLICT (user_id, slot, day) DO UPDATE
    SET count = u.count + 1
    WHERE u.count < LEAST(p_limit, CASE WHEN (SELECT pro FROM rights) THEN 10 ELSE 5 END)
  RETURNING count;
$$;
CREATE OR REPLACE FUNCTION public.hike_start(
  p_owner UUID, p_client_id TEXT, p_route JSONB, p_started TIMESTAMPTZ, p_expected_return TIMESTAMPTZ,
  p_checklist_done BOOLEAN, p_guardians UUID[]
)
RETURNS public.hikes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  h public.hikes;
  n INT;
BEGIN
  IF coalesce(cardinality(p_guardians), 0) = 0 THEN
    RAISE EXCEPTION 'guardian_required';
  END IF;
  -- Блокування: Наглядач не може відмовитись між перевіркою і записом.
  PERFORM 1 FROM public.guardian_links l
  WHERE l.owner_id = p_owner AND l.guardian_id = ANY (p_guardians) AND l.status = 'accepted'
  FOR SHARE;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> (SELECT count(DISTINCT g) FROM unnest(p_guardians) g) THEN
    RAISE EXCEPTION 'guardian_not_accepted';
  END IF;
  -- The free one-Guardian safety path does not consult billing.
  IF cardinality(p_guardians) > 3 THEN RAISE EXCEPTION 'pro_required'; END IF;
  IF cardinality(p_guardians) > 1 THEN
    IF NOT ('guardians_3' = ANY(public.get_pro_features(p_owner))) THEN
      RAISE EXCEPTION 'pro_required';
    END IF;
  END IF;
  INSERT INTO public.hikes (owner_id, client_id, status, route, started_at, expected_return, last_signal_at, checklist_done)
  VALUES (p_owner, p_client_id, 'active', p_route, p_started, p_expected_return, p_started, p_checklist_done)
  RETURNING * INTO h;
  INSERT INTO public.hike_guardians (hike_id, guardian_id)
  SELECT DISTINCT h.id, g FROM unnest(p_guardians) g;
  RETURN h;
END;
$$;

-- Account deletion cascades through entitlements, and the export includes only that account.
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
    'entitlements', coalesce((
      SELECT jsonb_agg(jsonb_build_object('source', e.source, 'state', e.state,
        'valid_until', e.valid_until, 'will_renew', e.will_renew, 'store', e.store,
        'product_id', e.product_id, 'environment', e.environment,
        'last_reconciled_at', e.last_reconciled_at) ORDER BY e.source)
      FROM public.entitlements e WHERE e.user_id = p_user_id
    ), '[]'::jsonb),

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
