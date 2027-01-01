-- Stage 1: no billing integration. Synthetic rows, all rolled back.
BEGIN;
INSERT INTO auth.users (id,email,is_anonymous) VALUES
 ('aff10000-0000-4000-8000-000000000001','pro-one@example.test',false),
 ('aff10000-0000-4000-8000-000000000002','pro-two@example.test',false),
 ('aff10000-0000-4000-8000-000000000003',NULL,true),
 ('aff10000-0000-4000-8000-000000000004','pro-master@example.test',false);
UPDATE public.users SET rating=1001, knowledge_certified_at=now()
 WHERE id='aff10000-0000-4000-8000-000000000004';

DO $$
DECLARE
  a CONSTANT uuid := 'aff10000-0000-4000-8000-000000000001';
  b CONSTANT uuid := 'aff10000-0000-4000-8000-000000000002';
  guest CONSTANT uuid := 'aff10000-0000-4000-8000-000000000003';
  master CONSTANT uuid := 'aff10000-0000-4000-8000-000000000004';
  st text;
  r int;
  r2 int;
  p uuid;
  v_hike_id uuid;
  t timestamptz := clock_timestamp();
  route jsonb := '[{"lat":50.4,"lng":28.6,"label":"Старт"}]';
  pubp uuid := gen_random_uuid();
  res jsonb;
  i int;
BEGIN
  IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 0 OR cardinality(public.get_pro_features(b)) IS DISTINCT FROM 0
      OR cardinality(public.get_pro_features(guest)) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'FAIL new users have Pro'; END IF;
  IF ('analysis_pro' = ANY(public.get_pro_features(master))) IS NOT TRUE THEN RAISE EXCEPTION 'FAIL master'; END IF;
  INSERT INTO public.entitlements (user_id,source,state,valid_until,environment) VALUES
    (a,'revenuecat','active',clock_timestamp()+interval '1 day','production'),
    (b,'revenuecat','active',clock_timestamp()+interval '1 day','sandbox'),
    (guest,'support','active',clock_timestamp()+interval '1 day','production');
  IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 13 OR NOT ('badge_premium'=ANY(public.get_pro_features(a))) THEN RAISE EXCEPTION 'FAIL current Pro benefits'; END IF;
  IF cardinality(public.get_pro_features(b)) IS DISTINCT FROM 0 OR cardinality(public.get_pro_features(guest)) IS DISTINCT FROM 0
   THEN RAISE EXCEPTION 'FAIL sandbox or guest granted Pro'; END IF;
  FOREACH st IN ARRAY ARRAY['pending','account_hold','paused','expired','refunded','revoked'] LOOP
    UPDATE public.entitlements SET state=st WHERE user_id=a;
    IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'FAIL inactive state %',st; END IF;
  END LOOP;
  UPDATE public.entitlements SET state='grace_period' WHERE user_id=a;
  IF ('guardians_3' = ANY(public.get_pro_features(a))) IS NOT TRUE THEN RAISE EXCEPTION 'FAIL grace'; END IF;
  UPDATE public.entitlements SET valid_until=clock_timestamp()-interval '1 second',state='active' WHERE user_id=a;
  IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'FAIL expired date'; END IF;
  INSERT INTO public.entitlements(user_id,source,state,valid_until,environment)
    VALUES (a,'support','active',clock_timestamp()+interval '1 day','production');
  IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 13 THEN RAISE EXCEPTION 'FAIL independent support'; END IF;
  UPDATE public.entitlements SET state='refunded' WHERE user_id=a AND source='revenuecat';
  IF ('analysis_pro' = ANY(public.get_pro_features(a))) IS NOT TRUE THEN RAISE EXCEPTION 'FAIL independent source lost'; END IF;
  INSERT INTO public.entitlements(user_id,source,state,valid_until,environment)
    VALUES (master,'revenuecat','refunded',clock_timestamp()+interval '1 day','production');
  IF cardinality(public.get_pro_features(master)) IS DISTINCT FROM 13 OR NOT ('badge_premium'=ANY(public.get_pro_features(master))) THEN RAISE EXCEPTION 'FAIL master lost'; END IF;
  -- Existing guards, quotas and owner identity.
  SELECT min(id),max(id) INTO r,r2 FROM public.regions;
  UPDATE public.users SET home_region_id=r WHERE id=a;
  IF public.apply_pro_region_change(a,r,r2) IS NOT TRUE
    OR public.apply_pro_region_change(a,r2,r) IS NOT FALSE THEN RAISE EXCEPTION 'FAIL region once'; END IF;
  IF public.apply_pro_region_change(b,r,r2) IS NOT FALSE THEN RAISE EXCEPTION 'FAIL foreign free region'; END IF;
  IF public.consume_analysis(b,2,10) IS NOT NULL THEN RAISE EXCEPTION 'FAIL free slot 2'; END IF;
  FOR i IN 1..5 LOOP
    IF public.consume_analysis(b,1,10) IS DISTINCT FROM i THEN RAISE EXCEPTION 'FAIL free usage'; END IF;
  END LOOP;
  IF public.consume_analysis(b,1,10) IS NOT NULL THEN RAISE EXCEPTION 'FAIL free quota'; END IF;
  FOR i IN 1..10 LOOP
    IF public.consume_analysis(a,2,10) IS DISTINCT FROM i THEN RAISE EXCEPTION 'FAIL Pro usage'; END IF;
  END LOOP;
  IF public.consume_analysis(a,2,10) IS NOT NULL THEN RAISE EXCEPTION 'FAIL Pro quota'; END IF;
  -- Populate through the normal RPC, with old timestamps so the unchanged weekly limit is separate.
  FOR i IN 1..15 LOOP
    p:=gen_random_uuid();
    res:=public.create_pick(p,a,gen_random_uuid(),50.4,30.5,'picks/pro.jpg','private',NULL);
    IF (res->>'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'FAIL Pro pick %: %',i,res; END IF;
    UPDATE public.mushroom_picks SET created_at=clock_timestamp()-interval '8 days' WHERE id=p;
  END LOOP;
  IF (SELECT allowed FROM public.can_create_pick(a,'private')) IS DISTINCT FROM false THEN RAISE EXCEPTION 'FAIL sixteenth private pick'; END IF;
  -- Visibility conversion obeys the same capacity and keeps the unchanged public rules.
  INSERT INTO public.rating_events(user_id,delta,reason) SELECT a,1,'pick_exif' FROM generate_series(1,201);
  res:=public.create_pick(pubp,a,gen_random_uuid(),50.4,30.5,'picks/p.jpg','public','boletus_edulis',NULL,
     '{"subject":"mushroom","top":[]}',false,NULL,50.41,30.51);
  IF (res->>'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'FAIL public fixture'; END IF;
  IF public.update_pick(a,pubp,'private')->>'code' IS DISTINCT FROM 'private_limit_reached' THEN
    RAISE EXCEPTION 'FAIL 16th via visibility'; END IF;
  PERFORM public.delete_pick(a,p);
  IF public.update_pick(a,pubp,'private')->'pick'->>'pick_type' IS DISTINCT FROM 'private' THEN
    RAISE EXCEPTION 'FAIL Pro visibility conversion'; END IF;
  INSERT INTO public.friendships(user_a,user_b,status,requested_by) VALUES
    (a,b,'accepted',a),(a,master,'accepted',a);
  INSERT INTO public.guardian_links(owner_id,guardian_id,status) VALUES (a,b,'accepted'),(a,master,'accepted');
  v_hike_id := (public.hike_start(a,'pro-test',route,t,t+interval '2 hours',true,ARRAY[b,master])).id;
  IF (SELECT count(*) FROM public.hike_guardians hg WHERE hg.hike_id = v_hike_id) IS DISTINCT FROM 2
    THEN RAISE EXCEPTION 'FAIL Pro guardians'; END IF;
  UPDATE public.entitlements SET state='revoked' WHERE user_id=a AND source='support';
  IF (SELECT count(*) FROM public.hike_guardians hg WHERE hg.hike_id = v_hike_id) IS DISTINCT FROM 2
    THEN RAISE EXCEPTION 'FAIL downgrade removed existing guardians'; END IF;
  UPDATE public.hikes SET status='closed',closed_at=clock_timestamp() WHERE id=v_hike_id;
  BEGIN
    PERFORM public.hike_start(a,'free-reject',route,t,t+interval '2 hours',true,ARRAY[b,master]);
    RAISE EXCEPTION 'FAIL free two guardians';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'pro_required' THEN RAISE; END IF;
  END;
  PERFORM public.hike_start(a,'free-one',route,t,t+interval '2 hours',true,ARRAY[b]);
  IF cardinality(public.get_pro_features(a)) IS DISTINCT FROM 0 OR (SELECT allowed FROM public.can_create_pick(a,'private')) IS DISTINCT FROM false
    THEN RAISE EXCEPTION 'FAIL downgrade'; END IF;
  IF (SELECT count(*) FROM public.mushroom_picks WHERE user_id=a AND pick_type='private' AND deleted_at IS NULL) IS DISTINCT FROM 15
    THEN RAISE EXCEPTION 'FAIL downgrade data removed'; END IF;
  IF public.consume_analysis(a,2,10) IS NOT NULL THEN RAISE EXCEPTION 'FAIL downgrade usage'; END IF;
  IF jsonb_array_length(public.export_user_data(a)->'entitlements') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'FAIL export'; END IF;
  PERFORM public.delete_user_account(a);
  IF EXISTS(SELECT 1 FROM public.entitlements WHERE user_id=a) THEN RAISE EXCEPTION 'FAIL delete cascade'; END IF;
END $$;

DO $$
DECLARE r text; t text; p text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
    FOREACH t IN ARRAY ARRAY['public.entitlements','public.billing_events'] LOOP
      FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE'] LOOP
        IF has_table_privilege(r,t,p) IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'FAIL % % %',r,t,p; END IF;
      END LOOP;
    END LOOP;
    IF has_function_privilege(r,'public.get_pro_features(uuid)','EXECUTE') IS DISTINCT FROM FALSE
       OR has_function_privilege(r,'public.apply_pro_region_change(uuid,int,int)','EXECUTE') IS DISTINCT FROM FALSE
      THEN RAISE EXCEPTION 'FAIL RPC privileges'; END IF;
  END LOOP;
END $$;
ROLLBACK;
