-- Archive deletion is separate from the live GPX authorization check.
-- One small, server-only history row per previously authorized account records
-- the end of its last confirmed access, even if an entitlement is overwritten.
CREATE TABLE public.hike_archive_pro_history (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  known_until timestamptz NOT NULL,
  lapsed_at timestamptz
);
ALTER TABLE public.hike_archive_pro_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hike_archive_pro_history FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.hike_archive_pro_history FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.hike_archive_pro_history TO service_role;

-- The central feature check remains the only access authority. The horizon is
-- metadata for deletion only: the latest confirmed paid/support end, or no
-- scheduled end for Master. Explicit withdrawal records the earlier DB time.
CREATE FUNCTION public.refresh_hike_archive_pro_history(p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE horizon timestamptz; checked_at timestamptz;
BEGIN
 -- Same account lock as billing and cleanup; skip deleted profiles during cascades.
 PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
 IF NOT FOUND THEN RETURN; END IF;
 checked_at:=clock_timestamp();
 IF 'gpx_tracks'=ANY(public.get_pro_features(p_user_id)) THEN
   SELECT CASE WHEN public.level_of(u.rating,u.knowledge_certified_at IS NOT NULL)='master'
     THEN 'infinity'::timestamptz
     ELSE (
       SELECT max(e.valid_until) FROM public.entitlements e
       WHERE e.user_id=u.id AND e.state IN ('active','grace_period')
         AND (e.environment='production' OR (e.source='revenuecat' AND e.environment='sandbox'
           AND EXISTS(SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=u.id)))
     ) END INTO horizon FROM public.users u WHERE u.id=p_user_id;
   IF NOT FOUND THEN RETURN; END IF;
   -- A grant can expire during the query. Never assume more time than known.
   INSERT INTO public.hike_archive_pro_history AS history(user_id,known_until,lapsed_at)
     VALUES(p_user_id,coalesce(horizon,checked_at),NULL)
     ON CONFLICT(user_id) DO UPDATE SET known_until=EXCLUDED.known_until,lapsed_at=NULL
     WHERE history.known_until IS DISTINCT FROM EXCLUDED.known_until OR history.lapsed_at IS NOT NULL;
 ELSE
   UPDATE public.hike_archive_pro_history
     SET lapsed_at=least(known_until,checked_at)
     WHERE user_id=p_user_id AND lapsed_at IS NULL;
 END IF;
END $$;
REVOKE ALL ON FUNCTION public.refresh_hike_archive_pro_history(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.refresh_hike_archive_pro_history(uuid) TO service_role;

-- Observe all sources without editing billing functions or the hike-close
-- safety path. The associated entitlement/profile change and history commit
-- together. Cascading deletion has no surviving account to mark.
CREATE FUNCTION public.track_hike_archive_pro_history()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_TABLE_NAME='users' THEN
   PERFORM public.refresh_hike_archive_pro_history(NEW.id);
 ELSIF TG_OP='DELETE' THEN
   PERFORM public.refresh_hike_archive_pro_history(OLD.user_id);
 ELSE
   IF TG_OP='UPDATE' AND OLD.user_id IS DISTINCT FROM NEW.user_id THEN
     PERFORM public.refresh_hike_archive_pro_history(OLD.user_id);
   END IF;
   PERFORM public.refresh_hike_archive_pro_history(NEW.user_id);
 END IF;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public.track_hike_archive_pro_history() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER hike_archive_entitlement_history
 AFTER INSERT OR UPDATE OR DELETE ON public.entitlements
 FOR EACH ROW EXECUTE FUNCTION public.track_hike_archive_pro_history();
CREATE TRIGGER hike_archive_master_insert_history
 AFTER INSERT ON public.users FOR EACH ROW
 WHEN (public.level_of(NEW.rating,NEW.knowledge_certified_at IS NOT NULL)='master')
 EXECUTE FUNCTION public.track_hike_archive_pro_history();
CREATE TRIGGER hike_archive_rating_history
 AFTER UPDATE OF rating,knowledge_certified_at ON public.users FOR EACH ROW
 WHEN ((public.level_of(OLD.rating,OLD.knowledge_certified_at IS NOT NULL)='master')
   IS DISTINCT FROM (public.level_of(NEW.rating,NEW.knowledge_certified_at IS NOT NULL)='master'))
 EXECUTE FUNCTION public.track_hike_archive_pro_history();
CREATE TRIGGER hike_archive_sandbox_history
 AFTER INSERT OR UPDATE OR DELETE ON public.billing_sandbox_testers
 FOR EACH ROW EXECUTE FUNCTION public.track_hike_archive_pro_history();
CREATE TRIGGER hike_archive_auth_history
 AFTER UPDATE OF is_anonymous,deleted_at ON auth.users
 FOR EACH ROW EXECUTE FUNCTION public.track_hike_archive_pro_history();

-- Adopt existing confirmed grants without inventing past access. For an
-- already inactive, previously dated grant whose exact withdrawal was not
-- recorded before this migration, the migration time is a conservative bound.
INSERT INTO public.hike_archive_pro_history(user_id,known_until,lapsed_at)
SELECT e.user_id,max(e.valid_until),
  CASE WHEN bool_and(e.state IN ('active','grace_period'))
       THEN least(max(e.valid_until),clock_timestamp()) ELSE clock_timestamp() END
FROM public.entitlements e JOIN auth.users a ON a.id=e.user_id
WHERE NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL
  AND e.state<>'pending' AND e.valid_until IS NOT NULL
  AND (e.environment='production' OR (e.source='revenuecat' AND e.environment='sandbox'
    AND EXISTS(SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=e.user_id)))
GROUP BY e.user_id;
DO $$
DECLARE u record;
BEGIN
 FOR u IN SELECT id FROM public.users
    WHERE 'gpx_tracks'=ANY(public.get_pro_features(id))
 LOOP
   PERFORM public.refresh_hike_archive_pro_history(u.id);
 END LOOP;
END $$;

-- The data portability export follows physical retention, not paid GPX
-- access. GPX/list still check current rights independently before returning
-- anything, while the owner can export their own retained personal data.
CREATE OR REPLACE FUNCTION public.hike_track_retained(p_user_id uuid,p_closed_at timestamptz)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $$
 SELECT p_closed_at IS NOT NULL AND p_closed_at>clock_timestamp()-interval '720 hours'
    AND (p_closed_at>clock_timestamp()-interval '24 hours'
         OR 'gpx_tracks'=ANY(public.get_pro_features(p_user_id))
         OR EXISTS (SELECT 1 FROM public.hike_archive_pro_history h WHERE h.user_id=p_user_id
           AND coalesce(h.lapsed_at,least(h.known_until,clock_timestamp()))>
             clock_timestamp()-interval '168 hours'));
$$;
REVOKE ALL ON FUNCTION public.hike_track_retained(uuid,timestamptz) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.hike_track_retained(uuid,timestamptz) TO service_role;

CREATE OR REPLACE FUNCTION public.cleanup_hike_archives()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE h record; affected int:=0; keep_points boolean;
  history_lapse timestamptz; checked_at timestamptz;
BEGIN
 FOR h IN SELECT x.id,x.owner_id,x.closed_at FROM public.hikes x
   LEFT JOIN public.hike_archive_pro_history history ON history.user_id=x.owner_id
   WHERE x.status='closed'
     AND ((EXISTS(SELECT 1 FROM public.hike_points p WHERE p.hike_id=x.id))
       OR (EXISTS(SELECT 1 FROM public.hike_archive_points p WHERE p.hike_id=x.id)
         AND x.closed_at<=clock_timestamp()-interval '24 hours'
         AND (x.closed_at<=clock_timestamp()-interval '720 hours'
           OR history.user_id IS NULL
           OR history.lapsed_at<=clock_timestamp()-interval '168 hours'
           OR (history.lapsed_at IS NULL AND history.known_until<=clock_timestamp()))))
   ORDER BY x.closed_at LIMIT 500 FOR UPDATE OF x SKIP LOCKED
 LOOP
   -- Each hike is its own PL/pgSQL subtransaction: failure rolls back only
   -- this hike and cannot stop the remainder of the bounded sweep.
   BEGIN
     checked_at:=clock_timestamp();
     IF h.closed_at<=checked_at-interval '720 hours' THEN
       keep_points:=false;
     ELSIF h.closed_at>checked_at-interval '24 hours' THEN
       keep_points:=true;
     ELSE
       PERFORM 1 FROM public.users WHERE id=h.owner_id FOR UPDATE SKIP LOCKED;
       IF NOT FOUND THEN CONTINUE; END IF;
       PERFORM public.refresh_hike_archive_pro_history(h.owner_id);
       SELECT lapsed_at INTO history_lapse
         FROM public.hike_archive_pro_history WHERE user_id=h.owner_id;
       keep_points:=FOUND AND (history_lapse IS NULL OR history_lapse>checked_at-interval '168 hours');
     END IF;
     IF keep_points THEN
       PERFORM public.move_hike_archive(h.id);
     ELSE
       DELETE FROM public.hike_archive_points WHERE hike_id=h.id;
       DELETE FROM public.hike_points WHERE hike_id=h.id;
     END IF;
     affected:=affected+1;
   EXCEPTION WHEN OTHERS THEN
     RAISE WARNING 'hike archive cleanup pending recovery';
   END;
 END LOOP;
 RETURN affected;
END $$;
REVOKE ALL ON FUNCTION public.cleanup_hike_archives() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.cleanup_hike_archives() TO service_role;
