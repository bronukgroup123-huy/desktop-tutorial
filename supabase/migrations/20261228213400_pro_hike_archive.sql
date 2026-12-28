-- Stage 5d: own GPX and 30-day hike archive.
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
                 'guardians_3','region_change_once','picks_pro_limit','second_region','badge_premium','compare_areas','weather_maps','gpx_tracks']::text[]
    ELSE ARRAY[]::text[] END;
$$;



-- Closed points are private, separate from the live Guardian transport and RLS.
CREATE TABLE public.hike_archive_points (
  hike_id uuid NOT NULL REFERENCES public.hikes(id) ON DELETE CASCADE,
  recorded_at timestamptz NOT NULL,
  lat double precision NOT NULL CHECK(lat BETWEEN -90 AND 90),
  lng double precision NOT NULL CHECK(lng BETWEEN -180 AND 180),
  accuracy real,
  low_accuracy boolean NOT NULL,
  PRIMARY KEY(hike_id,recorded_at)
);
ALTER TABLE public.hike_archive_points ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hike_archive_points FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.hike_archive_points FROM PUBLIC,anon,authenticated;
CREATE INDEX hikes_archive_closed_idx ON public.hikes(closed_at DESC,id) WHERE status='closed';

-- Protect late track delivery independently of the payment subsystem.
-- The earlier parallel audit migration may already install these identically named guards.
CREATE OR REPLACE FUNCTION public.hike_points_only_open()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_status text;
BEGIN
 SELECT h.status INTO v_status FROM public.hikes h WHERE h.id=NEW.hike_id FOR SHARE;
 IF v_status='closed' THEN RETURN NULL; END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.hike_points_only_open() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS hike_points_only_open ON public.hike_points;
CREATE TRIGGER hike_points_only_open BEFORE INSERT OR UPDATE ON public.hike_points
 FOR EACH ROW EXECUTE FUNCTION public.hike_points_only_open();

CREATE OR REPLACE FUNCTION public.hikes_closed_no_place()
RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 NEW.last_lat:=NULL; NEW.last_lng:=NULL; NEW.last_accuracy:=NULL;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.hikes_closed_no_place() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS hikes_closed_no_place ON public.hikes;
CREATE TRIGGER hikes_closed_no_place BEFORE UPDATE ON public.hikes
 FOR EACH ROW WHEN (NEW.status='closed' AND OLD.status='closed')
 EXECUTE FUNCTION public.hikes_closed_no_place();

-- If the archive move fails, the close still succeeds. Residual closed live rows
-- are not readable by anyone via the live API/RLS, and the cleanup retries the move.
DROP POLICY IF EXISTS hike_points_owner_or_guardian_read ON public.hike_points;
CREATE POLICY hike_points_owner_or_guardian_read ON public.hike_points FOR SELECT TO authenticated
 USING (public.is_registered() AND EXISTS(
   SELECT 1 FROM public.hikes h WHERE h.id=hike_points.hike_id AND h.status<>'closed'
    AND (h.owner_id=auth.uid() OR EXISTS(
      SELECT 1 FROM public.hike_guardians g WHERE g.hike_id=h.id AND g.guardian_id=auth.uid()))));

CREATE FUNCTION public.move_hike_archive(p_hike_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 WITH moved AS (
   DELETE FROM public.hike_points WHERE hike_id=p_hike_id
   RETURNING hike_id,recorded_at,lat,lng,accuracy,low_accuracy
 )
 INSERT INTO public.hike_archive_points(hike_id,recorded_at,lat,lng,accuracy,low_accuracy)
 SELECT hike_id,recorded_at,lat,lng,accuracy,low_accuracy FROM moved
 ON CONFLICT(hike_id,recorded_at) DO NOTHING;
$$;
REVOKE ALL ON FUNCTION public.move_hike_archive(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.move_hike_archive(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.hikes_on_close()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'closed' AND OLD.status <> 'closed' THEN
    SELECT COALESCE(round(sum(d)), 0)::int, count(*)::int + CASE WHEN count(*) > 0 THEN 1 ELSE 0 END
      INTO NEW.walked_m, NEW.points_count
    FROM (
      SELECT 2 * 6371000 * asin(sqrt(
               power(sin(radians(s.lat - s.plat) / 2), 2) +
               cos(radians(s.plat)) * cos(radians(s.lat)) * power(sin(radians(s.lng - s.plng) / 2), 2))) AS d
      FROM (
        SELECT p.lat, p.lng,
               lag(p.lat) OVER (ORDER BY p.recorded_at) AS plat,
               lag(p.lng) OVER (ORDER BY p.recorded_at) AS plng
        FROM public.hike_points p
        WHERE p.hike_id = NEW.id AND NOT p.low_accuracy
      ) s
      WHERE s.plat IS NOT NULL
    ) x;
    -- Closing never checks billing. A rollback of the archive move retains the
    -- points privately for repair without blocking the safety action.
    IF NEW.closed_reason='account' THEN
      DELETE FROM public.hike_points p WHERE p.hike_id=NEW.id;
    ELSE
      BEGIN
        PERFORM public.move_hike_archive(NEW.id);
      EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'hike archive move pending recovery';
      END;
    END IF;
    NEW.last_lat := NULL;
    NEW.last_lng := NULL;
    NEW.last_accuracy := NULL;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- Exact time windows use server time, not device time or calendar midnight.
CREATE FUNCTION public.hike_track_retained(p_user_id uuid,p_closed_at timestamptz)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $$
 SELECT p_closed_at IS NOT NULL AND p_closed_at>clock_timestamp()-interval '720 hours'
    AND (p_closed_at>clock_timestamp()-interval '24 hours'
         OR 'gpx_tracks'=ANY(public.get_pro_features(p_user_id)));
$$;
REVOKE ALL ON FUNCTION public.hike_track_retained(uuid,timestamptz) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.hike_track_retained(uuid,timestamptz) TO service_role;

CREATE FUNCTION public.list_hike_archives(p_user_id uuid,p_before timestamptz DEFAULT NULL,p_before_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
 IF NOT ('gpx_tracks'=ANY(public.get_pro_features(p_user_id))) THEN RAISE EXCEPTION 'pro_required'; END IF;
 IF (p_before IS NULL)<>(p_before_id IS NULL) THEN RAISE EXCEPTION 'validation_error'; END IF;
 WITH rows AS MATERIALIZED (
   SELECT h.id,h.started_at,h.closed_at,h.walked_m,
     EXISTS(SELECT 1 FROM public.hike_archive_points p WHERE p.hike_id=h.id AND NOT p.low_accuracy)
       OR EXISTS(SELECT 1 FROM public.hike_points p WHERE p.hike_id=h.id AND NOT p.low_accuracy) AS has_track,
     row_number() OVER(ORDER BY h.closed_at DESC,h.id DESC) AS rn
   FROM public.hikes h WHERE h.owner_id=p_user_id AND h.status='closed'
     AND h.closed_at>clock_timestamp()-interval '720 hours' AND h.closed_at<=clock_timestamp()
     AND h.closed_reason IS DISTINCT FROM 'account'
     AND (p_before IS NULL OR (h.closed_at,h.id)<(p_before,p_before_id))
   ORDER BY h.closed_at DESC,h.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(to_jsonb(r)-'rn' ORDER BY rn) FROM rows r WHERE rn<=50),'[]'::jsonb),
   'next_cursor',CASE WHEN EXISTS(SELECT 1 FROM rows WHERE rn=51)
       THEN (SELECT jsonb_build_object('before',closed_at,'before_id',id) FROM rows WHERE rn=50) ELSE NULL END)
 INTO result;
 RETURN result;
END $$;

CREATE FUNCTION public.get_hike_gpx_track(p_user_id uuid,p_hike_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE h public.hikes%ROWTYPE; points jsonb;
BEGIN
 PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
 IF NOT ('gpx_tracks'=ANY(public.get_pro_features(p_user_id))) THEN RAISE EXCEPTION 'pro_required'; END IF;
 SELECT * INTO h FROM public.hikes WHERE id=p_hike_id AND owner_id=p_user_id AND status='closed'
   AND closed_at>clock_timestamp()-interval '720 hours' AND closed_at<=clock_timestamp()
   AND closed_reason IS DISTINCT FROM 'account' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 -- Bound the response; do not silently truncate a long track.
 WITH pts AS (
   SELECT recorded_at,lat,lng,low_accuracy FROM public.hike_archive_points WHERE hike_id=h.id
   UNION
   SELECT recorded_at,lat,lng,low_accuracy FROM public.hike_points WHERE hike_id=h.id
 ), bounded AS (SELECT * FROM pts ORDER BY recorded_at LIMIT 20001)
 SELECT coalesce(jsonb_agg(to_jsonb(bounded) ORDER BY recorded_at),'[]'::jsonb) INTO points FROM bounded;
 IF jsonb_array_length(points)>20000 THEN RAISE EXCEPTION 'archive_too_large'; END IF;
 RETURN jsonb_build_object('closed_at',h.closed_at,'points',points);
END $$;
REVOKE ALL ON FUNCTION public.list_hike_archives(uuid,timestamptz,uuid),public.get_hike_gpx_track(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.list_hike_archives(uuid,timestamptz,uuid),public.get_hike_gpx_track(uuid,uuid) TO service_role;

-- Physical cleanup in bounded batches, never touches an open hike. A billing
-- failure cannot close a hike or delete a live track. Recheck entitlement under
-- the same user lock as billing reconciliation before deleting 24h–30d data.
CREATE FUNCTION public.cleanup_hike_archives()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE h record; affected int:=0; eligible boolean;
BEGIN
 FOR h IN SELECT x.id,x.owner_id,x.closed_at FROM public.hikes x
   WHERE x.status='closed'
     AND ((EXISTS(SELECT 1 FROM public.hike_points p WHERE p.hike_id=x.id))
       OR (EXISTS(SELECT 1 FROM public.hike_archive_points p WHERE p.hike_id=x.id)
         AND x.closed_at<=clock_timestamp()-interval '24 hours'
         AND (x.closed_at<=clock_timestamp()-interval '720 hours'
           OR NOT ('gpx_tracks'=ANY(public.get_pro_features(x.owner_id))))))
   ORDER BY x.closed_at LIMIT 500 FOR UPDATE OF x SKIP LOCKED
 LOOP
   IF h.closed_at<=clock_timestamp()-interval '720 hours' THEN
     eligible:=false;
   ELSIF h.closed_at>clock_timestamp()-interval '24 hours' THEN
     eligible:=true;
   ELSE
     PERFORM 1 FROM public.users WHERE id=h.owner_id FOR UPDATE SKIP LOCKED;
     IF NOT FOUND THEN CONTINUE; END IF;
     eligible:=public.hike_track_retained(h.owner_id,h.closed_at);
   END IF;
   IF eligible THEN
     PERFORM public.move_hike_archive(h.id);
   ELSE
     DELETE FROM public.hike_archive_points WHERE hike_id=h.id;
     DELETE FROM public.hike_points WHERE hike_id=h.id;
   END IF;
   affected:=affected+1;
 END LOOP;
 RETURN affected;
END $$;
REVOKE ALL ON FUNCTION public.cleanup_hike_archives() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.cleanup_hike_archives() TO service_role;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron') THEN
   PERFORM cron.schedule('hike-archive-cleanup','*/5 * * * *',$job$SELECT public.cleanup_hike_archives()$job$);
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
            FROM (
              SELECT lat,lng,accuracy,recorded_at FROM public.hike_points WHERE hike_id=h.id
                AND (h.status<>'closed' OR public.hike_track_retained(p_user_id,h.closed_at))
              UNION
              SELECT lat,lng,accuracy,recorded_at FROM public.hike_archive_points WHERE hike_id=h.id
                AND h.status='closed' AND public.hike_track_retained(p_user_id,h.closed_at)
            ) pt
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

-- Preserve the parallel audit route fallback; actual retained GPS may also verify own recent feedback.
CREATE OR REPLACE FUNCTION public.trip_feedback_context(
  p_user_id UUID, p_day DATE, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION
)
RETURNS TABLE (source TEXT, area_id UUID, hike_id UUID, title TEXT, predicted_level TEXT, predicted_species TEXT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ),
  fv AS (
    SELECT 'forecast'::TEXT AS source, v.area_id, NULL::UUID AS hike_id, v.title,
           d->>'level' AS predicted_level, d->>'species' AS predicted_species, 1 AS prio, v.viewed_on
    FROM public.forecast_views v
    CROSS JOIN here
    CROSS JOIN LATERAL jsonb_array_elements(v.days) d
    WHERE v.user_id = p_user_id
      AND v.viewed_on BETWEEN p_day - 3 AND p_day
      AND d->>'date' = p_day::TEXT
      AND extensions.ST_DWithin(v.center, here.g, 5000 + v.size_km * 500)
  ),
  hk AS (
    SELECT 'hike'::TEXT, NULL::UUID, h.id, NULL::TEXT, NULL::TEXT, NULL::TEXT, 2, p_day
    FROM public.hikes h CROSS JOIN here
    WHERE h.owner_id = p_user_id
      AND h.status = 'closed'
      AND h.closed_at > now() - INTERVAL '12 hours'
      AND (EXISTS (
        SELECT 1 FROM public.hike_archive_points pt WHERE pt.hike_id=h.id AND NOT pt.low_accuracy
          AND extensions.ST_DWithin(
            extensions.ST_SetSRID(extensions.ST_MakePoint(pt.lng,pt.lat),4326)::extensions.geography,here.g,5000)
      ) OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(h.route) p
        WHERE extensions.ST_DWithin(
          extensions.ST_SetSRID(extensions.ST_MakePoint((p->>'lng')::float8, (p->>'lat')::float8), 4326)::extensions.geography,
          here.g, 5000 + LEAST(COALESCE(h.walked_m, 0), 10000))
      ))
  )
  SELECT source, area_id, hike_id, title, predicted_level, predicted_species
  FROM (SELECT * FROM fv UNION ALL SELECT * FROM hk) c
  ORDER BY prio, viewed_on DESC
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.trip_feedback_context(UUID, DATE, DOUBLE PRECISION, DOUBLE PRECISION)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trip_feedback_context(UUID, DATE, DOUBLE PRECISION, DOUBLE PRECISION)
  TO service_role;
