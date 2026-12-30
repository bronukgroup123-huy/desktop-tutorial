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
                 'guardians_3','region_change_once','picks_pro_limit','second_region']::text[]
    ELSE ARRAY[]::text[] END;
$$;

-- Stage 4: optional additional region. No paid grant is created by this migration.
-- The profile remains the single owner of both region selections; deletion cascades as before.
ALTER TABLE public.users
  ADD COLUMN extra_region_id integer REFERENCES public.regions(id),
  ADD CONSTRAINT users_distinct_extra_region CHECK (
    extra_region_id IS NULL OR
    (home_region_id IS NOT NULL AND extra_region_id <> home_region_id)
  );

-- Always read entitlement at the database clock; stored extra_region_id is NOT a grant.
CREATE FUNCTION public.get_accessible_region_ids(p_user_id uuid)
RETURNS integer[]
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT coalesce((
    SELECT CASE
      WHEN u.home_region_id IS NULL THEN ARRAY[]::integer[]
      WHEN u.extra_region_id IS NOT NULL AND 'second_region' = ANY(public.get_pro_features(u.id))
        THEN ARRAY[u.home_region_id,u.extra_region_id]
      ELSE ARRAY[u.home_region_id]
    END
    FROM public.users u WHERE u.id=p_user_id
  ), ARRAY[]::integer[]);
$$;
REVOKE ALL ON FUNCTION public.get_accessible_region_ids(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_accessible_region_ids(uuid) TO service_role;

-- Selection is one-time, idempotent for the same region, and synchronized with home changes.
-- Support can change the stored selection via its own controlled server operation.
CREATE FUNCTION public.select_extra_region(p_user_id uuid,p_region_id integer)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_home integer; v_extra integer;
BEGIN
  SELECT home_region_id,extra_region_id INTO v_home,v_extra
    FROM public.users WHERE id=p_user_id FOR UPDATE;
  IF NOT FOUND OR v_home IS NULL THEN RETURN 'home_region_required'; END IF;
  IF NOT ('second_region'=ANY(public.get_pro_features(p_user_id))) THEN RETURN 'pro_required'; END IF;
  IF p_region_id IS NULL OR p_region_id=v_home THEN RETURN 'invalid_extra_region'; END IF;
  IF v_extra=p_region_id THEN RETURN 'ok'; END IF;
  IF v_extra IS NOT NULL THEN RETURN 'extra_region_change_not_allowed'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regions WHERE id=p_region_id) THEN RETURN 'region_not_found'; END IF;
  UPDATE public.users SET extra_region_id=p_region_id WHERE id=p_user_id;
  RETURN 'ok';
END;
$$;
REVOKE ALL ON FUNCTION public.select_extra_region(uuid,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.select_extra_region(uuid,integer) TO service_role;

-- Resolve against the permitted polygons, preferring the home region in overlapping geometry.
CREATE FUNCTION public.accessible_region_for_point(p_user_id uuid,p_lat double precision,p_lng double precision)
RETURNS integer
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT r.id FROM unnest(public.get_accessible_region_ids(p_user_id)) WITH ORDINALITY AS r(id,ord)
  WHERE public.point_in_region(p_lat,p_lng,r.id)
  ORDER BY r.ord LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.accessible_region_for_point(uuid,double precision,double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.accessible_region_for_point(uuid,double precision,double precision) TO service_role;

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


-- Edge write entry points recheck current region rights immediately before mutation.
CREATE FUNCTION public.create_pick_guarded(
  p_id uuid,p_user_id uuid,p_client_id uuid,p_lat double precision,p_lng double precision,
  p_photo_path text,p_visibility text,p_species_id text,p_description text,p_ai_check jsonb,
  p_twin_alert boolean,p_captured_at timestamptz,p_display_lat double precision,p_display_lng double precision
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('create_pick:'||p_user_id::text,0));
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  IF public.accessible_region_for_point(p_user_id,p_lat,p_lng) IS NULL THEN
    RETURN jsonb_build_object('allowed',false,'created',false,'code','outside_home_region','message','Точка поза доступними вам областями');
  END IF;
  RETURN public.create_pick(p_id,p_user_id,p_client_id,p_lat,p_lng,p_photo_path,p_visibility,p_species_id,p_description,p_ai_check,
    p_twin_alert,p_captured_at,p_display_lat,p_display_lng);
END;
$$;
REVOKE ALL ON FUNCTION public.create_pick_guarded(uuid,uuid,uuid,double precision,double precision,text,text,text,text,jsonb,boolean,timestamptz,double precision,double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_pick_guarded(uuid,uuid,uuid,double precision,double precision,text,text,text,text,jsonb,boolean,timestamptz,double precision,double precision) TO service_role;

CREATE FUNCTION public.create_analysis_area_guarded(p_user_id uuid,p_max_slots int,p_lat double precision,p_lng double precision,p_size_km int,p_region_id int)
RETURNS TABLE(id uuid,slot smallint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.users WHERE users.id=p_user_id FOR UPDATE;
  IF public.accessible_region_for_point(p_user_id,p_lat,p_lng) IS DISTINCT FROM p_region_id OR p_region_id IS NULL
    THEN RAISE EXCEPTION 'outside_home_region'; END IF;
  RETURN QUERY SELECT a.id,a.slot FROM public.create_analysis_area(p_user_id,p_max_slots,p_lat,p_lng,p_size_km,p_region_id) a;
END;
$$;
REVOKE ALL ON FUNCTION public.create_analysis_area_guarded(uuid,int,double precision,double precision,int,int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_analysis_area_guarded(uuid,int,double precision,double precision,int,int) TO service_role;

CREATE FUNCTION public.assert_analysis_region(p_user_id uuid,p_area_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  IF NOT EXISTS(
    SELECT 1 FROM public.analysis_areas a WHERE a.id=p_area_id AND a.user_id=p_user_id
      AND a.region_id=ANY(public.get_accessible_region_ids(p_user_id))
      AND ((a.slot=1 AND a.size_km=5) OR 'analysis_pro'=ANY(public.get_pro_features(p_user_id)))
  ) THEN RAISE EXCEPTION 'pro_required'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.assert_analysis_region(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assert_analysis_region(uuid,uuid) TO service_role;

CREATE FUNCTION public.save_analysis_result_guarded(p_user_id uuid,p_area_id uuid,p_result jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_analysis_region(p_user_id,p_area_id);
  PERFORM public.save_analysis_result(p_user_id,p_area_id,p_result);
END;
$$;
REVOKE ALL ON FUNCTION public.save_analysis_result_guarded(uuid,uuid,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_analysis_result_guarded(uuid,uuid,jsonb) TO service_role;

CREATE FUNCTION public.save_forest_override_guarded(p_user_id uuid,p_area_id uuid,p_override jsonb,p_result jsonb)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_analysis_region(p_user_id,p_area_id);
  RETURN public.save_forest_override(p_user_id,p_area_id,p_override,p_result);
END;
$$;
REVOKE ALL ON FUNCTION public.save_forest_override_guarded(uuid,uuid,jsonb,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_forest_override_guarded(uuid,uuid,jsonb,jsonb) TO service_role;

-- Fresh region access for authenticated map reads and photo reporting; the existing
-- functions continue to own coordinate privacy, ownership, limits and photo moderation.
CREATE FUNCTION public.assert_accessible_region(p_user_id uuid,p_region_id int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF p_region_id IS NULL OR NOT (p_region_id=ANY(public.get_accessible_region_ids(p_user_id))) THEN
    RAISE EXCEPTION 'outside_home_region';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.assert_accessible_region(uuid,int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assert_accessible_region(uuid,int) TO service_role;

CREATE FUNCTION public.get_picks_map_guarded(p_user_id uuid,p_region_id int,p_min_lng double precision,p_min_lat double precision,p_max_lng double precision,p_max_lat double precision,p_include_private boolean,p_limit int)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_accessible_region(p_user_id,p_region_id);
  RETURN public.get_picks_map(p_user_id,p_region_id,p_min_lng,p_min_lat,p_max_lng,p_max_lat,p_include_private,p_limit);
END;
$$;
REVOKE ALL ON FUNCTION public.get_picks_map_guarded(uuid,int,double precision,double precision,double precision,double precision,boolean,int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_picks_map_guarded(uuid,int,double precision,double precision,double precision,double precision,boolean,int) TO service_role;

CREATE FUNCTION public.get_pick_card_guarded(p_user_id uuid,p_region_id int,p_pick_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_accessible_region(p_user_id,p_region_id);
  RETURN public.get_pick_card(p_user_id,p_region_id,p_pick_id);
END;
$$;
REVOKE ALL ON FUNCTION public.get_pick_card_guarded(uuid,int,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_pick_card_guarded(uuid,int,uuid) TO service_role;

CREATE FUNCTION public.get_forest_zones_geojson_region_guarded(p_user_id uuid,p_region_id int,p_min_lng double precision,p_min_lat double precision,p_max_lng double precision,p_max_lat double precision,p_max_features int,p_tolerance double precision)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_accessible_region(p_user_id,p_region_id);
  RETURN public.get_forest_zones_geojson_region(p_region_id,p_min_lng,p_min_lat,p_max_lng,p_max_lat,p_max_features,p_tolerance);
END;
$$;
REVOKE ALL ON FUNCTION public.get_forest_zones_geojson_region_guarded(uuid,int,double precision,double precision,double precision,double precision,int,double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_forest_zones_geojson_region_guarded(uuid,int,double precision,double precision,double precision,double precision,int,double precision) TO service_role;

CREATE FUNCTION public.report_pick_photo_guarded(p_user_id uuid,p_region_id int,p_pick_id uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.assert_accessible_region(p_user_id,p_region_id);
  RETURN public.report_pick_photo(p_user_id,p_region_id,p_pick_id,p_reason);
END;
$$;
REVOKE ALL ON FUNCTION public.report_pick_photo_guarded(uuid,int,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.report_pick_photo_guarded(uuid,int,uuid,text) TO service_role;

-- Making an existing point public or creating a new share is a new action.
-- Reading, deleting, revoking, making private and editing its description remain possible.
CREATE FUNCTION public.update_pick_guarded(p_user_id uuid,p_pick_id uuid,p_visibility text,p_set_description boolean,p_description text,p_display_lat double precision,p_display_lng double precision,p_ai_check jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_pick public.mushroom_picks;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('create_pick:'||p_user_id::text,0));
  IF p_visibility='public' THEN
    SELECT * INTO v_pick FROM public.mushroom_picks WHERE id=p_pick_id AND user_id=p_user_id AND deleted_at IS NULL;
    IF FOUND AND v_pick.pick_type<>'public' AND public.accessible_region_for_point(p_user_id,extensions.ST_Y(v_pick.geom::extensions.geometry),extensions.ST_X(v_pick.geom::extensions.geometry)) IS NULL THEN
      RETURN jsonb_build_object('ok',false,'code','outside_home_region','message','Точка поза доступними областями');
    END IF;
  END IF;
  RETURN public.update_pick(p_user_id,p_pick_id,p_visibility,p_set_description,p_description,p_display_lat,p_display_lng,p_ai_check);
END;
$$;
REVOKE ALL ON FUNCTION public.update_pick_guarded(uuid,uuid,text,boolean,text,double precision,double precision,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.update_pick_guarded(uuid,uuid,text,boolean,text,double precision,double precision,jsonb) TO service_role;

CREATE FUNCTION public.share_pick_guarded(p_user_id uuid,p_pick_id uuid,p_recipient_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_pick public.mushroom_picks;
BEGIN
  SELECT * INTO v_pick FROM public.mushroom_picks WHERE id=p_pick_id AND user_id=p_user_id AND deleted_at IS NULL;
  IF FOUND AND public.accessible_region_for_point(p_user_id,extensions.ST_Y(v_pick.geom::extensions.geometry),extensions.ST_X(v_pick.geom::extensions.geometry)) IS NULL THEN
    RETURN jsonb_build_object('ok',false,'code','outside_home_region','message','Точка поза доступними областями');
  END IF;
  RETURN public.share_pick(p_user_id,p_pick_id,p_recipient_ids);
END;
$$;
REVOKE ALL ON FUNCTION public.share_pick_guarded(uuid,uuid,uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.share_pick_guarded(uuid,uuid,uuid[]) TO service_role;
