BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff70000-0000-4000-8000-000000000001','archive-pro@example.test',false),
 ('aff70000-0000-4000-8000-000000000002','archive-free@example.test',false),
 ('aff70000-0000-4000-8000-000000000003',NULL,true),
 ('aff70000-0000-4000-8000-000000000004','archive-other@example.test',false),
 ('aff70000-0000-4000-8000-000000000005','archive-master@example.test',false);
UPDATE public.users SET rating=1001,knowledge_certified_at=now() WHERE id='aff70000-0000-4000-8000-000000000005';
INSERT INTO public.entitlements(user_id,source,state,valid_until,environment) VALUES
 ('aff70000-0000-4000-8000-000000000001','support','active',clock_timestamp()+interval '1 day','production'),
 ('aff70000-0000-4000-8000-000000000003','support','active',clock_timestamp()+interval '1 day','production'),
 ('aff70000-0000-4000-8000-000000000004','support','active',clock_timestamp()+interval '1 day','production');

CREATE FUNCTION pg_temp.archive_fixture(u uuid,closed timestamptz) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE h uuid; t timestamptz:=coalesce(closed,clock_timestamp());
BEGIN
 INSERT INTO public.hikes(owner_id,route,started_at,expected_return,last_lat,last_lng,status)
 VALUES(u,'[{"lat":50.4,"lng":28.6,"label":"Старт"}]',t-interval '2 hours',t+interval '1 hour',50.4,28.6,'active')
 RETURNING id INTO h;
 INSERT INTO public.hike_points(hike_id,lat,lng,accuracy,recorded_at,low_accuracy)
 VALUES(h,50.4,28.6,8,t-interval '1 hour',false),(h,50.41,28.61,300,t-interval '30 minutes',true);
 IF closed IS NOT NULL THEN UPDATE public.hikes SET status='closed',closed_at=closed,closed_reason='home' WHERE id=h; END IF;
 RETURN h;
END $$;
DO $$
DECLARE
 a uuid:='aff70000-0000-4000-8000-000000000001'; b uuid:='aff70000-0000-4000-8000-000000000002';
 g uuid:='aff70000-0000-4000-8000-000000000003'; other_user uuid:='aff70000-0000-4000-8000-000000000004';
 good uuid; recent_free uuid; old_free uuid; expired_pro uuid; old_pro uuid; hard_lapse uuid; open_hike uuid; res jsonb;
BEGIN
 good:=pg_temp.archive_fixture(a,clock_timestamp()-interval '48 hours');
 recent_free:=pg_temp.archive_fixture(b,clock_timestamp()-interval '23 hours');
 old_free:=pg_temp.archive_fixture(b,clock_timestamp()-interval '24 hours 1 second');
 old_pro:=pg_temp.archive_fixture(a,clock_timestamp()-interval '720 hours 1 second');
 expired_pro:=pg_temp.archive_fixture(other_user,clock_timestamp()-interval '49 hours');
 open_hike:=pg_temp.archive_fixture(a,NULL);
 UPDATE public.hikes SET status='sos' WHERE id=open_hike;
 IF EXISTS(SELECT 1 FROM public.hike_points WHERE hike_id=good)
 OR (SELECT count(*) FROM public.hike_archive_points WHERE hike_id=good) IS DISTINCT FROM 2
 OR (SELECT last_lat FROM public.hikes WHERE id=good) IS NOT NULL THEN RAISE EXCEPTION 'FAIL private archive move'; END IF;
 -- Late track and place update cannot resurrect the live track.
 INSERT INTO public.hike_points(hike_id,recorded_at,lat,lng) VALUES(good,clock_timestamp(),50.4,28.6);
 UPDATE public.hikes SET last_lat=50.4,last_lng=28.6 WHERE id=good;
 IF EXISTS(SELECT 1 FROM public.hike_points WHERE hike_id=good) OR (SELECT last_lat FROM public.hikes WHERE id=good) IS NOT NULL THEN RAISE EXCEPTION 'FAIL late track'; END IF;
 res:=public.list_hike_archives(a,NULL,NULL);
 IF jsonb_array_length(res->'items') IS DISTINCT FROM 1 OR res->'items'->0->>'id' IS DISTINCT FROM good::text THEN RAISE EXCEPTION 'FAIL list scope'; END IF;
 res:=public.get_hike_gpx_track(a,good);
 IF jsonb_array_length(res->'points') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL export'; END IF;
 IF public.get_hike_gpx_track(other_user,good) IS NOT NULL OR public.get_hike_gpx_track(a,old_pro) IS NOT NULL
 OR public.get_hike_gpx_track(a,open_hike) IS NOT NULL THEN RAISE EXCEPTION 'FAIL foreign, old or active'; END IF;
 BEGIN PERFORM public.list_hike_archives(b,NULL,NULL); RAISE EXCEPTION 'FAIL free';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.get_hike_gpx_track(g,good); RAISE EXCEPTION 'FAIL guest';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 -- Account data portability is not the paid GPX feature, and observes exact retention.
 res:=public.export_user_data(b);
 IF (SELECT jsonb_array_length(x->'track') FROM jsonb_array_elements(res->'hikes') x WHERE x->>'id'=recent_free::text) IS DISTINCT FROM 2
 OR (SELECT jsonb_array_length(x->'track') FROM jsonb_array_elements(res->'hikes') x WHERE x->>'id'=old_free::text) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'FAIL privacy export window'; END IF;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=other_user;
 BEGIN PERFORM public.get_hike_gpx_track(other_user,expired_pro); RAISE EXCEPTION 'FAIL refund';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 PERFORM public.cleanup_hike_archives();
 IF EXISTS(SELECT 1 FROM public.hike_archive_points WHERE hike_id IN(old_free,old_pro)) THEN RAISE EXCEPTION 'FAIL purge'; END IF;
 IF (SELECT count(*) FROM public.hike_archive_points WHERE hike_id=expired_pro) IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL renewal grace'; END IF;
 res:=public.export_user_data(other_user);
 IF (SELECT jsonb_array_length(x->'track') FROM jsonb_array_elements(res->'hikes') x WHERE x->>'id'=expired_pro::text) IS DISTINCT FROM 2
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(res->'hikes') x WHERE x->>'id'=good::text)
 THEN RAISE EXCEPTION 'FAIL grace privacy export'; END IF;
 UPDATE public.entitlements SET state='active',valid_until=clock_timestamp()+interval '1 day' WHERE user_id=other_user;
 IF jsonb_array_length(public.get_hike_gpx_track(other_user,expired_pro)->'points') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL renewed archive'; END IF;
 -- A second independent source prevents a lapse until the final source ends.
 INSERT INTO public.entitlements(user_id,source,state,valid_until,environment)
 VALUES(other_user,'revenuecat','active',clock_timestamp()+interval '2 days','production');
 UPDATE public.entitlements SET state='refunded' WHERE user_id=other_user AND source='support';
 IF (SELECT lapsed_at FROM public.hike_archive_pro_history WHERE user_id=other_user) IS NOT NULL
 OR jsonb_array_length(public.get_hike_gpx_track(other_user,expired_pro)->'points') IS DISTINCT FROM 2
 THEN RAISE EXCEPTION 'FAIL overlapping grants'; END IF;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=other_user AND source='revenuecat';
 IF NOT EXISTS(SELECT 1 FROM public.hike_archive_pro_history
   WHERE user_id=other_user AND lapsed_at>clock_timestamp()-interval '1 minute')
 THEN RAISE EXCEPTION 'FAIL end history'; END IF;
 hard_lapse:=pg_temp.archive_fixture(other_user,clock_timestamp()-interval '720 hours 1 second');
 UPDATE public.hike_archive_pro_history SET lapsed_at=clock_timestamp()-interval '6 days 23 hours' WHERE user_id=other_user;
 PERFORM public.cleanup_hike_archives();
 IF (SELECT count(*) FROM public.hike_archive_points WHERE hike_id=expired_pro) IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL grace window'; END IF;
 IF EXISTS(SELECT 1 FROM public.hike_archive_points WHERE hike_id=hard_lapse) THEN RAISE EXCEPTION 'FAIL hard archive cap during grace'; END IF;
 UPDATE public.hike_archive_pro_history SET lapsed_at=clock_timestamp()-interval '7 days 1 second' WHERE user_id=other_user;
 PERFORM public.cleanup_hike_archives();
 IF EXISTS(SELECT 1 FROM public.hike_archive_points WHERE hike_id=expired_pro) THEN RAISE EXCEPTION 'FAIL grace deadline'; END IF;
 IF (SELECT count(*) FROM public.hike_archive_points WHERE hike_id IN(good,recent_free)) IS DISTINCT FROM 4
 OR (SELECT count(*) FROM public.hike_points WHERE hike_id=open_hike) IS DISTINCT FROM 2
 OR (SELECT status FROM public.hikes WHERE id=open_hike) IS DISTINCT FROM 'sos' THEN RAISE EXCEPTION 'FAIL keep valid/SOS'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.hikes WHERE id=expired_pro) THEN RAISE EXCEPTION 'FAIL metadata'; END IF;
 IF has_table_privilege('authenticated','public.hike_archive_pro_history','SELECT') IS DISTINCT FROM FALSE
 OR has_table_privilege('anon','public.hike_archive_pro_history','INSERT') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.refresh_hike_archive_pro_history(uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_table_privilege('authenticated','public.hike_archive_points','SELECT') IS DISTINCT FROM FALSE
 OR has_table_privilege('anon','public.hike_archive_points','INSERT') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.get_hike_gpx_track(uuid,uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.list_hike_archives(uuid,timestamp with time zone,uuid)','EXECUTE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'FAIL privileges'; END IF;
END $$;

-- An ordinary lapse without a webhook uses the actual last expiry, not the
-- cleanup observation time or the phone clock.
DO $$
DECLARE u uuid:='aff70000-0000-4000-8000-000000000001'; expiry timestamptz;
BEGIN
 expiry:=clock_timestamp()+interval '1 second';
 UPDATE public.entitlements SET valid_until=expiry WHERE user_id=u AND source='support';
 PERFORM pg_sleep(1.2);
 PERFORM public.cleanup_hike_archives();
 IF (SELECT lapsed_at FROM public.hike_archive_pro_history WHERE user_id=u) IS DISTINCT FROM expiry
 THEN RAISE EXCEPTION 'FAIL natural lapse date'; END IF;
 UPDATE public.entitlements SET valid_until=clock_timestamp()+interval '1 day' WHERE user_id=u AND source='support';
 IF (SELECT lapsed_at FROM public.hike_archive_pro_history WHERE user_id=u) IS NOT NULL
 THEN RAISE EXCEPTION 'FAIL clear lapse on renewal'; END IF;
END $$;

-- Master grant, keyset pagination, and bounded full-file size.
DO $$
DECLARE master_user uuid:='aff70000-0000-4000-8000-000000000005';
 h uuid; r jsonb; page2 jsonb; i int;
BEGIN
 h:=pg_temp.archive_fixture(master_user,clock_timestamp()-interval '2 hours');
 IF jsonb_array_length(public.get_hike_gpx_track(master_user,h)->'points') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL Master'; END IF;
 UPDATE public.users SET rating=0,knowledge_certified_at=NULL WHERE id=master_user;
 IF NOT EXISTS(SELECT 1 FROM public.hike_archive_pro_history WHERE user_id=master_user AND lapsed_at IS NOT NULL) THEN RAISE EXCEPTION 'FAIL Master loss tracking'; END IF;
 UPDATE public.users SET rating=1001,knowledge_certified_at=now() WHERE id=master_user;
 IF (SELECT lapsed_at FROM public.hike_archive_pro_history WHERE user_id=master_user) IS NOT NULL THEN RAISE EXCEPTION 'FAIL Master return'; END IF;
 FOR i IN 1..51 LOOP
   INSERT INTO public.hikes(owner_id,route,started_at,expected_return,status,closed_at,closed_reason)
   VALUES(master_user,'[{"lat":50.4,"lng":28.6,"label":"Старт"}]',clock_timestamp()-interval '3 hours',
     clock_timestamp()-interval '1 hour','closed',clock_timestamp()-interval '1 hour'-make_interval(secs=>i),'home');
 END LOOP;
 r:=public.list_hike_archives(master_user,NULL,NULL);
 IF jsonb_array_length(r->'items') IS DISTINCT FROM 50 OR jsonb_typeof(r->'next_cursor') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'FAIL page'; END IF;
 page2:=public.list_hike_archives(master_user,(r->'next_cursor'->>'before')::timestamptz,(r->'next_cursor'->>'before_id')::uuid);
 IF jsonb_array_length(page2->'items') IS DISTINCT FROM 2 OR page2->'next_cursor' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'FAIL page 2'; END IF;
 INSERT INTO public.hike_archive_points(hike_id,recorded_at,lat,lng,accuracy,low_accuracy)
 SELECT h,'2026-01-01 00:00+00'::timestamptz+make_interval(secs=>g.point_no),50.4,28.6,8,false
 FROM generate_series(1,20001) AS g(point_no);
 BEGIN PERFORM public.get_hike_gpx_track(master_user,h); RAISE EXCEPTION 'FAIL bounded export';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'archive_too_large' THEN RAISE; END IF; END;
END $$;

-- Simulate archive write failure: close still succeeds, a later sweep safely retries.
CREATE FUNCTION pg_temp.fail_archive_move() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'fixture archive unavailable'; END $$;
CREATE TRIGGER fixture_archive_failure BEFORE INSERT ON public.hike_archive_points FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_archive_move();
DO $$
DECLARE h uuid;
BEGIN
 h:=pg_temp.archive_fixture('aff70000-0000-4000-8000-000000000002',clock_timestamp()-interval '1 hour');
 IF (SELECT status FROM public.hikes WHERE id=h) IS DISTINCT FROM 'closed'
 OR NOT EXISTS(SELECT 1 FROM public.hike_points WHERE hike_id=h) THEN RAISE EXCEPTION 'FAIL close resilience'; END IF;
END $$;
DROP TRIGGER fixture_archive_failure ON public.hike_archive_points;
SELECT public.cleanup_hike_archives();
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.hike_points p JOIN public.hikes h ON h.id=p.hike_id
   WHERE h.status='closed' AND h.owner_id='aff70000-0000-4000-8000-000000000002') THEN RAISE EXCEPTION 'FAIL recovery'; END IF;
END $$;

-- A failed deletion rolls back only that hike; the sweep handles others.
CREATE FUNCTION pg_temp.fail_archive_delete() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD.hike_id::text=current_setting('archive.fixture_failure',true) THEN RAISE EXCEPTION 'fixture cleanup unavailable'; END IF;
 RETURN OLD;
END $$;
CREATE TRIGGER fixture_archive_delete_failure BEFORE DELETE ON public.hike_archive_points FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_archive_delete();
DO $$
DECLARE u uuid:='aff70000-0000-4000-8000-000000000002'; failed_hike uuid; other_hike uuid;
BEGIN
 failed_hike:=pg_temp.archive_fixture(u,clock_timestamp()-interval '50 hours');
 other_hike:=pg_temp.archive_fixture(u,clock_timestamp()-interval '49 hours');
 PERFORM set_config('archive.fixture_failure',failed_hike::text,true);
 PERFORM public.cleanup_hike_archives();
 IF (SELECT count(*) FROM public.hike_archive_points WHERE hike_id=failed_hike) IS DISTINCT FROM 2
 OR EXISTS(SELECT 1 FROM public.hike_archive_points WHERE hike_id=other_hike)
 THEN RAISE EXCEPTION 'FAIL cleanup isolation'; END IF;
END $$;
DROP TRIGGER fixture_archive_delete_failure ON public.hike_archive_points;
SELECT public.cleanup_hike_archives();

-- Direct client role cannot access either archive data or retained closed live fallback.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','aff70000-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claims','{"sub":"aff70000-0000-4000-8000-000000000001","is_anonymous":false}',true);
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.hike_points p JOIN public.hikes h ON h.id=p.hike_id WHERE h.status='closed') THEN RAISE EXCEPTION 'FAIL RLS closed track'; END IF;
 BEGIN PERFORM count(*) FROM public.hike_archive_points; RAISE EXCEPTION 'FAIL RLS raw archive';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$
DECLARE ids uuid[];
BEGIN
 SELECT array_agg(id) INTO ids FROM public.hikes WHERE owner_id='aff70000-0000-4000-8000-000000000002';
 PERFORM public.delete_user_account('aff70000-0000-4000-8000-000000000002');
 IF EXISTS(SELECT 1 FROM public.hike_archive_points WHERE hike_id=ANY(ids)) THEN RAISE EXCEPTION 'FAIL deletion cascade'; END IF;
 PERFORM public.delete_user_account('aff70000-0000-4000-8000-000000000004');
 IF EXISTS(SELECT 1 FROM public.hike_archive_pro_history WHERE user_id='aff70000-0000-4000-8000-000000000004') THEN RAISE EXCEPTION 'FAIL history deletion cascade'; END IF;
END $$;
ROLLBACK;
