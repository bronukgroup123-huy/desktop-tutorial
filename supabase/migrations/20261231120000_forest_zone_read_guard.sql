-- Keep forest geometry behind the region-checked v1 endpoint. The current
-- Flutter client uses downloadable map files or v1-forest-zones; service_role
-- still reads geometry and runs the region-checked RPC. Do not remove data,
-- legacy function signatures, or public offline map assets.
REVOKE SELECT ON TABLE public.forest_zones FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.forest_zones TO service_role;

-- The legacy view is present in some deployments but not on a fresh database.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_views
             WHERE schemaname = 'public' AND viewname = 'forest_zones_geojson') THEN
    REVOKE SELECT ON TABLE public.forest_zones_geojson FROM PUBLIC, anon, authenticated;
    GRANT SELECT ON TABLE public.forest_zones_geojson TO service_role;
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION public.get_forest_zones_geojson(
  DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_forest_zones_geojson(
  DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT)
  TO service_role;
