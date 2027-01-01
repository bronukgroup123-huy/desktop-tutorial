BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff80000-0000-4000-8000-000000000001','overview-pro@example.test',false),
 ('aff80000-0000-4000-8000-000000000002','overview-free@example.test',false),
 ('aff80000-0000-4000-8000-000000000003',NULL,true),
 ('aff80000-0000-4000-8000-000000000004','overview-master@example.test',false);
UPDATE public.users SET rating=1001,knowledge_certified_at=now() WHERE id='aff80000-0000-4000-8000-000000000004';
INSERT INTO public.entitlements(user_id,source,state,valid_until,environment) VALUES
 ('aff80000-0000-4000-8000-000000000001','support','active',clock_timestamp()+interval '1 day','production'),
 ('aff80000-0000-4000-8000-000000000003','support','active',clock_timestamp()+interval '1 day','production');
DO $$
DECLARE
 a uuid:='aff80000-0000-4000-8000-000000000001'; b uuid:='aff80000-0000-4000-8000-000000000002';
 g uuid:='aff80000-0000-4000-8000-000000000003'; m uuid:='aff80000-0000-4000-8000-000000000004';
 home int; original jsonb; result jsonb; built timestamptz;
BEGIN
 SELECT id INTO home FROM public.regions WHERE slug='lvivska';
 UPDATE public.users SET home_region_id=home WHERE id=a;
 original:=public.get_ukraine_overview(a);
 IF jsonb_array_length(original->'regions') IS DISTINCT FROM 27 OR octet_length(original::text)>290000
 OR jsonb_array_length(original->'bbox') IS DISTINCT FROM 4 THEN RAISE EXCEPTION 'FAIL geometry or size'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(original->'regions') r
   WHERE NOT (r ?& ARRAY['id','slug','name','geometry'])
    OR EXISTS(SELECT 1 FROM jsonb_object_keys(r) k WHERE k NOT IN('id','slug','name','geometry'))
    OR r->'geometry'->>'type' NOT IN('Polygon','MultiPolygon'))
 THEN RAISE EXCEPTION 'FAIL output scope'; END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(original->'regions') r WHERE r->>'slug'='krym')
 THEN RAISE EXCEPTION 'FAIL incomplete boundaries'; END IF;
 SELECT built_at INTO built FROM public.ukraine_overview_cache WHERE singleton;
 result:=public.get_ukraine_overview(m);
 IF result<>original OR (SELECT built_at FROM public.ukraine_overview_cache WHERE singleton)<>built
 THEN RAISE EXCEPTION 'FAIL shared cache'; END IF;
 BEGIN PERFORM public.get_ukraine_overview(b); RAISE EXCEPTION 'FAIL Free cache';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 BEGIN PERFORM public.get_ukraine_overview(g); RAISE EXCEPTION 'FAIL guest cache';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 IF public.get_accessible_region_ids(a)<>ARRAY[home] THEN RAISE EXCEPTION 'FAIL region rights widened'; END IF;
 UPDATE public.entitlements SET state='refunded' WHERE user_id=a;
 BEGIN PERFORM public.get_ukraine_overview(a); RAISE EXCEPTION 'FAIL refunded cache';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'pro_required' THEN RAISE; END IF; END;
 UPDATE public.regions SET name=name WHERE id=home;
 IF EXISTS(SELECT 1 FROM public.ukraine_overview_cache) THEN RAISE EXCEPTION 'FAIL invalidation'; END IF;
 result:=public.get_ukraine_overview(m);
 IF result<>original OR NOT EXISTS(SELECT 1 FROM public.ukraine_overview_cache) THEN RAISE EXCEPTION 'FAIL rebuild'; END IF;
 IF has_table_privilege('authenticated','public.ukraine_overview_cache','SELECT') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.get_ukraine_overview(uuid)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('anon','public.build_ukraine_overview_cache()','EXECUTE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'FAIL privileges'; END IF;
END $$;
ROLLBACK;
