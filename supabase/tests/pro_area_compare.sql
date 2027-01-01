BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff50000-0000-4000-8000-000000000001','compare-pro@example.test',false),
 ('aff50000-0000-4000-8000-000000000002','compare-free@example.test',false),
 ('aff50000-0000-4000-8000-000000000003',NULL,true);
DO $$
DECLARE
 a CONSTANT uuid := 'aff50000-0000-4000-8000-000000000001';
 b CONSTANT uuid := 'aff50000-0000-4000-8000-000000000002';
 g CONSTANT uuid := 'aff50000-0000-4000-8000-000000000003';
 h int; e int; x uuid; y uuid; z uuid; req uuid:=gen_random_uuid(); req2 uuid:=gen_random_uuid();
 lease uuid; res jsonb; d date:=(clock_timestamp() AT TIME ZONE 'Europe/Kyiv')::date;
BEGIN
 SELECT id INTO h FROM public.regions WHERE slug='kyiv';
 SELECT id INTO e FROM public.regions WHERE slug='lvivska';
 UPDATE public.users SET home_region_id=h WHERE id IN (a,b,g);
 INSERT INTO public.entitlements(user_id,source,state,valid_until,environment) VALUES
 (a,'support','active',clock_timestamp()+interval '1 day','production'),
 (g,'support','active',clock_timestamp()+interval '1 day','production');
 PERFORM public.select_extra_region(a,e);
 SELECT id INTO x FROM public.create_analysis_area_guarded(a,3,50.45,30.52,5,h);
 SELECT id INTO y FROM public.create_analysis_area_guarded(a,3,49.84,24.03,10,e);
 SELECT id INTO z FROM public.create_analysis_area_guarded(b,1,50.45,30.52,5,h);
 BEGIN PERFORM public.reserve_area_compare(b,req,ARRAY[x,y],d);
   RAISE EXCEPTION 'FAIL free'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.reserve_area_compare(g,req,ARRAY[x,y],d);
   RAISE EXCEPTION 'FAIL guest'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.reserve_area_compare(a,req,ARRAY[x,z],d);
   RAISE EXCEPTION 'FAIL foreign'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'not_found' THEN RAISE; END IF; END;
 BEGIN PERFORM public.reserve_area_compare(a,req,ARRAY[x,x],d);
   RAISE EXCEPTION 'FAIL duplicate'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'validation_error' THEN RAISE; END IF; END;
 res:=public.reserve_area_compare(a,req,ARRAY[x,y],d);
 lease:=(res->>'lease')::uuid;
 IF lease IS NULL OR public.analysis_used_today(a,1) IS DISTINCT FROM 1 OR public.analysis_used_today(a,2) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'FAIL debit'; END IF;
 BEGIN PERFORM public.reserve_area_compare(a,req,ARRAY[x,y],d);
   RAISE EXCEPTION 'FAIL duplicate pending'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'compare_in_progress' THEN RAISE; END IF; END;
 PERFORM public.finish_area_compare(a,req,lease,'{"ranking":[]}'::jsonb);
 PERFORM public.abort_area_compare(a,req,lease);
 res:=public.reserve_area_compare(a,req,ARRAY[y,x],d);
 IF res->'result' IS DISTINCT FROM '{"ranking":[]}'::jsonb OR public.analysis_used_today(a,1) IS DISTINCT FROM 1 OR public.analysis_used_today(a,2) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'FAIL idempotence'; END IF;
 IF jsonb_array_length(public.export_user_data(a)->'analysis_comparisons') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'FAIL export'; END IF;
 res:=public.reserve_area_compare(a,req2,ARRAY[x,y],d);
 lease:=(res->>'lease')::uuid;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=a;
 BEGIN PERFORM public.finish_area_compare(a,req2,lease,'{}');
   RAISE EXCEPTION 'FAIL revoked commit'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 PERFORM public.abort_area_compare(a,req2,lease);
 PERFORM public.abort_area_compare(a,req2,lease);
 IF public.analysis_used_today(a,1) IS DISTINCT FROM 1 OR public.analysis_used_today(a,2) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'FAIL refund'; END IF;
 UPDATE public.entitlements SET state='active' WHERE user_id=a;
 UPDATE public.analysis_usage SET count=10 WHERE user_id=a AND slot=2 AND day=d;
 BEGIN PERFORM public.reserve_area_compare(a,req2,ARRAY[x,y],d);
   RAISE EXCEPTION 'FAIL quota'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'analysis_limit_reached' THEN RAISE; END IF; END;
 IF public.analysis_used_today(a,1) IS DISTINCT FROM 1 OR public.analysis_used_today(a,2) IS DISTINCT FROM 10 THEN RAISE EXCEPTION 'FAIL atomic debit'; END IF;
 IF has_table_privilege('authenticated','public.analysis_comparisons','SELECT') IS DISTINCT FROM FALSE
 OR has_table_privilege('anon','public.analysis_comparisons','INSERT') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.reserve_area_compare(uuid,uuid,uuid[],date)','EXECUTE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'FAIL privileges'; END IF;
END $$;
ROLLBACK;
