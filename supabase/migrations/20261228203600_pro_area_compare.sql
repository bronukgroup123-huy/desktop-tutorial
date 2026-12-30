-- Stage 5b: expose comparison as an implemented benefit.
CREATE OR REPLACE FUNCTION public.get_pro_features(p_user_id uuid)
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
          WHERE e.user_id = u.id
            AND (e.environment = 'production' OR (e.source = 'revenuecat' AND e.environment = 'sandbox'
              AND EXISTS (SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=u.id)))
            AND e.state IN ('active', 'grace_period')
            AND e.valid_until > clock_timestamp()
        ))
  ) THEN ARRAY['analysis_pro','forecast_extended','week_animation','wave_alerts',
                 'guardians_3','region_change_once','picks_pro_limit','second_region','badge_premium','compare_areas']::text[]
    ELSE ARRAY[]::text[] END;
$$;

-- Short-lived idempotency records with user-bound leases. All access is through service RPCs.
CREATE TABLE public.analysis_comparisons (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  lease uuid NOT NULL,
  area_ids uuid[] NOT NULL,
  slots smallint[] NOT NULL,
  forecast_day date NOT NULL,
  usage_day date NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  result jsonb,
  PRIMARY KEY(user_id,request_id)
);
CREATE INDEX analysis_comparisons_usage_day_idx ON public.analysis_comparisons(usage_day);
ALTER TABLE public.analysis_comparisons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.analysis_comparisons FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.analysis_comparisons FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.assert_compare_areas(p_user_id uuid,p_area_ids uuid[],p_date date)
RETURNS smallint[] LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE slots smallint[]; today date := (clock_timestamp() AT TIME ZONE 'Europe/Kyiv')::date;
BEGIN
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  IF NOT ('compare_areas'=ANY(public.get_pro_features(p_user_id))) THEN
    RAISE EXCEPTION 'pro_required';
  END IF;
  IF p_date IS NULL OR p_date<today OR p_date>today+6
    OR p_area_ids IS NULL OR cardinality(p_area_ids) NOT BETWEEN 2 AND 3
    OR (SELECT count(DISTINCT x) FROM unnest(p_area_ids) x)<>cardinality(p_area_ids)
  THEN RAISE EXCEPTION 'validation_error'; END IF;
  -- Lock the actual rows so a concurrent deletion cannot invalidate a committed comparison.
  PERFORM 1 FROM public.analysis_areas a WHERE a.user_id=p_user_id AND a.id=ANY(p_area_ids) ORDER BY a.slot FOR UPDATE;
  SELECT array_agg(a.slot ORDER BY a.slot) INTO slots
    FROM public.analysis_areas a
    WHERE a.user_id=p_user_id AND a.id=ANY(p_area_ids)
      AND a.region_id=ANY(public.get_accessible_region_ids(p_user_id));
  IF coalesce(cardinality(slots),0)<>cardinality(p_area_ids) THEN RAISE EXCEPTION 'not_found'; END IF;
  RETURN slots;
END $$;

CREATE FUNCTION public.reserve_area_compare(p_user_id uuid,p_request_id uuid,p_area_ids uuid[],p_date date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE slots smallint[]; s smallint; n int; v_day date; rec public.analysis_comparisons%ROWTYPE;
  ids uuid[]; token uuid:=gen_random_uuid(); counts jsonb:='{}'::jsonb;
BEGIN
  slots:=public.assert_compare_areas(p_user_id,p_area_ids,p_date);
  v_day:=(clock_timestamp() AT TIME ZONE 'Europe/Kyiv')::date;
  SELECT array_agg(x ORDER BY x) INTO ids FROM unnest(p_area_ids) x;
  -- Reclaim expired workers exactly once, on their original quota day.
  FOR rec IN DELETE FROM public.analysis_comparisons
    WHERE user_id=p_user_id AND result IS NULL AND created_at<clock_timestamp()-interval '10 minutes'
    RETURNING *
  LOOP
    UPDATE public.analysis_usage u SET count=greatest(0,u.count-1)
      WHERE u.user_id=p_user_id AND u.day=rec.usage_day AND u.slot=ANY(rec.slots);
  END LOOP;
  DELETE FROM public.analysis_comparisons WHERE user_id=p_user_id AND usage_day<v_day-1;
  SELECT * INTO rec FROM public.analysis_comparisons WHERE user_id=p_user_id AND request_id=p_request_id;
  IF FOUND THEN
    IF rec.area_ids<>ids OR rec.forecast_day<>p_date THEN RAISE EXCEPTION 'validation_error'; END IF;
    IF rec.result IS NULL THEN RAISE EXCEPTION 'compare_in_progress'; END IF;
    RETURN jsonb_build_object('result',rec.result);
  END IF;
  -- Sorted row locks and one transaction: any exhausted slot rolls back all debits.
  FOREACH s IN ARRAY slots LOOP
    INSERT INTO public.analysis_usage AS u(user_id,slot,day,count)
      VALUES(p_user_id,s,v_day,1)
      ON CONFLICT(user_id,slot,day) DO UPDATE SET count=u.count+1 WHERE u.count<10
      RETURNING count INTO n;
    IF n IS NULL THEN RAISE EXCEPTION 'analysis_limit_reached'; END IF;
    counts:=counts||jsonb_build_object(s::text,n);
  END LOOP;
  INSERT INTO public.analysis_comparisons(user_id,request_id,lease,area_ids,slots,forecast_day,usage_day)
    VALUES(p_user_id,p_request_id,token,ids,slots,p_date,v_day);
  RETURN jsonb_build_object('lease',token,'counts',counts);
END $$;

CREATE FUNCTION public.finish_area_compare(p_user_id uuid,p_request_id uuid,p_lease uuid,p_result jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE rec public.analysis_comparisons%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  SELECT * INTO rec FROM public.analysis_comparisons WHERE user_id=p_user_id AND request_id=p_request_id AND lease=p_lease;
  IF NOT FOUND THEN RAISE EXCEPTION 'compare_in_progress'; END IF;
  PERFORM public.assert_compare_areas(p_user_id,rec.area_ids,rec.forecast_day);
  IF rec.result IS NOT NULL THEN RETURN rec.result; END IF;
  IF p_result IS NULL OR jsonb_typeof(p_result)<>'object' THEN RAISE EXCEPTION 'validation_error'; END IF;
  UPDATE public.analysis_comparisons SET result=p_result WHERE user_id=p_user_id AND request_id=p_request_id;
  RETURN p_result;
END $$;

CREATE FUNCTION public.abort_area_compare(p_user_id uuid,p_request_id uuid,p_lease uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE rec public.analysis_comparisons%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  DELETE FROM public.analysis_comparisons WHERE user_id=p_user_id AND request_id=p_request_id
    AND lease=p_lease AND result IS NULL RETURNING * INTO rec;
  IF FOUND THEN
    UPDATE public.analysis_usage u SET count=greatest(0,u.count-1)
      WHERE u.user_id=p_user_id AND u.day=rec.usage_day AND u.slot=ANY(rec.slots);
  END IF;
END $$;
REVOKE ALL ON FUNCTION public.assert_compare_areas(uuid,uuid[],date),
  public.reserve_area_compare(uuid,uuid,uuid[],date),public.finish_area_compare(uuid,uuid,uuid,jsonb),
  public.abort_area_compare(uuid,uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assert_compare_areas(uuid,uuid[],date),
  public.reserve_area_compare(uuid,uuid,uuid[],date),public.finish_area_compare(uuid,uuid,uuid,jsonb),
  public.abort_area_compare(uuid,uuid,uuid) TO service_role;

-- Old comparison responses need not survive more than two Kyiv calendar days.
-- Expired pending records from those days cannot affect today's quota.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_cron') THEN
    PERFORM cron.schedule('analysis-compare-cleanup','37 * * * *',
      $job$DELETE FROM public.analysis_comparisons WHERE usage_day<(clock_timestamp() AT TIME ZONE 'Europe/Kyiv')::date-1$job$);
  END IF;
END $$;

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

    'analysis_comparisons', coalesce((
      SELECT jsonb_agg(jsonb_build_object('area_ids', c.area_ids, 'date', c.forecast_day,
        'created_at', c.created_at, 'result', c.result) ORDER BY c.created_at)
      FROM public.analysis_comparisons c WHERE c.user_id=p_user_id AND c.result IS NOT NULL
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
        'extra_region', (SELECT er.slug FROM public.regions er WHERE er.id=u.extra_region_id),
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
