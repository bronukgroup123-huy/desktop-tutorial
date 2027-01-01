BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff60000-0000-4000-8000-000000000001','weather-pro@example.test',false),
 ('aff60000-0000-4000-8000-000000000002','weather-free@example.test',false),
 ('aff60000-0000-4000-8000-000000000003',NULL,true);
DO $$
DECLARE
 a uuid:='aff60000-0000-4000-8000-000000000001';
 b uuid:='aff60000-0000-4000-8000-000000000002';
 g uuid:='aff60000-0000-4000-8000-000000000003';
 h int; e int; x uuid; y uuid; z uuid; result jsonb;
BEGIN
 SELECT id INTO h FROM public.regions WHERE slug='kyiv';
 SELECT id INTO e FROM public.regions WHERE slug='lvivska';
 UPDATE public.users SET home_region_id=h WHERE id IN(a,b,g);
 INSERT INTO public.entitlements(user_id,source,state,valid_until,environment) VALUES
 (a,'support','active',clock_timestamp()+interval '1 day','production'),
 (g,'support','active',clock_timestamp()+interval '1 day','production');
 PERFORM public.select_extra_region(a,e);
 SELECT id INTO x FROM public.create_analysis_area_guarded(a,3,50.45,30.52,5,h);
 SELECT id INTO y FROM public.create_analysis_area_guarded(a,3,49.84,24.03,10,e);
 SELECT id INTO z FROM public.create_analysis_area_guarded(b,1,50.45,30.52,5,h);
 result:=public.get_analysis_forest_grid(a,x);
 IF jsonb_array_length(result->'forest') IS DISTINCT FROM 9 OR jsonb_array_length(result->'bbox') IS DISTINCT FROM 4 THEN RAISE EXCEPTION 'FAIL 3x3'; END IF;
 result:=public.get_analysis_forest_grid(a,y);
 IF jsonb_array_length(result->'forest') IS DISTINCT FROM 25 THEN RAISE EXCEPTION 'FAIL 5x5'; END IF;
 BEGIN PERFORM public.get_analysis_forest_grid(b,z); RAISE EXCEPTION 'FAIL free';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.get_analysis_forest_grid(g,x); RAISE EXCEPTION 'FAIL guest';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.get_analysis_forest_grid(a,z); RAISE EXCEPTION 'FAIL foreign';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=a;
 BEGIN PERFORM public.get_analysis_forest_grid(a,x); RAISE EXCEPTION 'FAIL refunded';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 IF has_function_privilege('anon','public.get_analysis_forest_grid(uuid,uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.get_analysis_forest_grid(uuid,uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.assert_weather_map_access(uuid,uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_table_privilege('authenticated','public.weather_cache','SELECT') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'FAIL privileges'; END IF;
END $$;
ROLLBACK;
