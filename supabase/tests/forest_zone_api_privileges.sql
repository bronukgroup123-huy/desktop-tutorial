-- Forest geometry is served by the region-checked Edge Function, not the raw
-- public-schema relations or retired unbounded geometry RPC. Test effective
-- privileges, including PUBLIC and column-level grants.
BEGIN;
DO $$
DECLARE
  role_name text;
  relation_name regclass;
  legacy_rpc constant regprocedure :=
    'public.get_forest_zones_geojson(double precision,double precision,double precision,double precision,integer)'::regprocedure;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH relation_name IN ARRAY ARRAY['public.forest_zones'::regclass, to_regclass('public.forest_zones_geojson')] LOOP
      IF relation_name IS NOT NULL AND
         (has_table_privilege(role_name, relation_name, 'SELECT') OR
          has_any_column_privilege(role_name, relation_name, 'SELECT')) THEN
        RAISE EXCEPTION 'client role has unguarded forest geometry read privilege';
      END IF;
    END LOOP;
    IF has_function_privilege(role_name, legacy_rpc, 'EXECUTE') IS DISTINCT FROM FALSE THEN
      RAISE EXCEPTION 'client role has unguarded forest geometry RPC privilege';
    END IF;
  END LOOP;
  IF has_table_privilege('service_role', 'public.forest_zones', 'SELECT') IS NOT TRUE
     OR has_function_privilege('service_role', legacy_rpc, 'EXECUTE') IS NOT TRUE
     OR has_function_privilege('service_role',
       'public.get_forest_zones_geojson_region_guarded(uuid,integer,double precision,double precision,double precision,double precision,integer,double precision)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION 'forest geometry service role lost access';
  END IF;
END $$;
SET LOCAL ROLE service_role;
SELECT count(*) FROM public.forest_zones;
RESET ROLE;
ROLLBACK;
