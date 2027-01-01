BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff40000-0000-4000-8000-000000000001','region-pro@example.test',false),
 ('aff40000-0000-4000-8000-000000000002','region-free@example.test',false),
 ('aff40000-0000-4000-8000-000000000003',NULL,true);
DO $$
DECLARE
 a CONSTANT uuid := 'aff40000-0000-4000-8000-000000000001';
 b CONSTANT uuid := 'aff40000-0000-4000-8000-000000000002';
 g CONSTANT uuid := 'aff40000-0000-4000-8000-000000000003';
 h integer; e integer; e2 integer; area uuid; pick uuid:=gen_random_uuid(); response jsonb;
BEGIN
 SELECT id INTO h FROM public.regions WHERE slug='kyiv';
 SELECT id INTO e FROM public.regions WHERE slug='lvivska';
 SELECT id INTO e2 FROM public.regions WHERE slug='odeska';
 IF cardinality(public.get_accessible_region_ids(a))<>0 THEN RAISE EXCEPTION 'no home'; END IF;
 UPDATE public.users SET home_region_id=h WHERE id IN(a,b,g);
 INSERT INTO public.entitlements(user_id,source,state,valid_until,environment) VALUES
 (a,'support','active',clock_timestamp()+interval '1 day','production'),
 (g,'support','active',clock_timestamp()+interval '1 day','production');
 IF public.select_extra_region(b,e)<>'pro_required' OR public.select_extra_region(g,e)<>'pro_required' THEN RAISE EXCEPTION 'free/guest'; END IF;
 IF public.select_extra_region(a,h)<>'invalid_extra_region' THEN RAISE EXCEPTION 'duplicate home'; END IF;
 IF public.select_extra_region(a,e)<>'ok' OR public.select_extra_region(a,e)<>'ok' THEN RAISE EXCEPTION 'selection/retry'; END IF;
 IF public.select_extra_region(a,e2)<>'extra_region_change_not_allowed' THEN RAISE EXCEPTION 'one selection'; END IF;
 IF public.get_accessible_region_ids(a)<>ARRAY[h,e] OR public.get_accessible_region_ids(b)<>ARRAY[h] THEN RAISE EXCEPTION 'region rights'; END IF;
 IF public.accessible_region_for_point(a,49.84,24.03) IS DISTINCT FROM e
    OR public.accessible_region_for_point(b,49.84,24.03) IS NOT NULL THEN RAISE EXCEPTION 'point access'; END IF;
 SELECT id INTO area FROM public.create_analysis_area_guarded(a,3,49.84,24.03,5,e);
 IF area IS NULL THEN RAISE EXCEPTION 'extra area'; END IF;
 PERFORM public.create_analysis_area_guarded(a,3,50.45,30.52,5,h);
 PERFORM public.create_analysis_area_guarded(a,3,50.45,30.52,5,h);
 IF EXISTS(SELECT 1 FROM public.create_analysis_area_guarded(a,3,49.84,24.03,5,e))
 THEN RAISE EXCEPTION 'shared slots'; END IF;
 response:=public.create_pick_guarded(pick,a,gen_random_uuid(),49.84,24.03,'picks/test.jpg','private',NULL,NULL,NULL,false,NULL,NULL,NULL);
 IF (response->>'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'extra pick'; END IF;
 PERFORM public.save_analysis_result_guarded(a,area,'{}'::jsonb);
 IF (public.export_user_data(a)->'profile'->>'extra_region') IS NULL THEN RAISE EXCEPTION 'export'; END IF;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=a;
 IF public.get_accessible_region_ids(a)<>ARRAY[h] OR (SELECT extra_region_id FROM public.users WHERE id=a)<>e THEN RAISE EXCEPTION 'downgrade retention'; END IF;
 BEGIN
   PERFORM public.save_analysis_result_guarded(a,area,'{"changed":true}'::jsonb);
   RAISE EXCEPTION 'expiry allowed analysis';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 response:=public.create_pick_guarded(gen_random_uuid(),a,gen_random_uuid(),49.84,24.03,'picks/test2.jpg','private',NULL,NULL,NULL,false,NULL,NULL,NULL);
 IF response->>'code'<>'outside_home_region' THEN RAISE EXCEPTION 'expiry allowed point'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.mushroom_picks WHERE id=pick AND user_id=a)
 OR NOT EXISTS(SELECT 1 FROM public.analysis_areas WHERE id=area AND user_id=a)
 THEN RAISE EXCEPTION 'expiry removed data'; END IF;
 BEGIN
   PERFORM public.get_picks_map_guarded(a,e,NULL,NULL,NULL,NULL,true,5);
   RAISE EXCEPTION 'expiry allowed map';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'outside_home_region' THEN RAISE; END IF; END;
 BEGIN
   PERFORM public.get_forest_zones_geojson_region_guarded(a,e,NULL,NULL,NULL,NULL,1,0);
   RAISE EXCEPTION 'expiry allowed forest';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'outside_home_region' THEN RAISE; END IF; END;
 UPDATE public.entitlements SET state='active' WHERE user_id=a;
 IF public.get_accessible_region_ids(a)<>ARRAY[h,e] THEN RAISE EXCEPTION 'restore'; END IF;
 IF has_function_privilege('authenticated','public.select_extra_region(uuid,integer)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('anon','public.get_accessible_region_ids(uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.accessible_region_for_point(uuid,double precision,double precision)','EXECUTE') IS DISTINCT FROM FALSE
 THEN RAISE EXCEPTION 'public privileges'; END IF;
END $$;
ROLLBACK;
