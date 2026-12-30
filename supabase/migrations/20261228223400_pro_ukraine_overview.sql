-- Stage 5e: country boundary-only overview.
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
                 'guardians_3','region_change_once','picks_pro_limit','second_region','badge_premium','compare_areas','weather_maps','gpx_tracks','map_all_ukraine']::text[]
    ELSE ARRAY[]::text[] END;
$$;

-- Cached public administrative boundaries only, not user-specific map data.
-- The aggregate API is available only after current Pro authorization.
CREATE TABLE public.ukraine_overview_cache (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 payload jsonb NOT NULL,
 built_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(octet_length(payload::text)<=290000)
);
ALTER TABLE public.ukraine_overview_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ukraine_overview_cache FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.ukraine_overview_cache FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.build_ukraine_overview_cache()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb; tolerance double precision;
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('ukraine-overview-cache',0));
 SELECT payload INTO result FROM public.ukraine_overview_cache WHERE singleton;
 IF FOUND THEN RETURN result; END IF;
 -- Never omit an administrative unit to make the response fit. Simplify all
 -- with a bounded server-selected tolerance and reject oversized source data.
 FOREACH tolerance IN ARRAY ARRAY[0.02,0.04,0.08,0.12,0.20]::double precision[] LOOP
   WITH bounds AS (
     SELECT extensions.ST_Extent(polygon) AS box FROM public.regions
   ), parts AS (
     SELECT r.id,r.name,r.slug,
       extensions.ST_AsGeoJSON(extensions.ST_SimplifyPreserveTopology(r.polygon,tolerance),4)::jsonb AS geometry
     FROM public.regions r
   )
   SELECT jsonb_build_object(
     'bbox',jsonb_build_array(extensions.ST_XMin(b.box),extensions.ST_YMin(b.box),
                              extensions.ST_XMax(b.box),extensions.ST_YMax(b.box)),
     'regions',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.slug) FROM parts p),'[]'::jsonb),
     'source_label','Межі: geoBoundaries / OpenStreetMap (ODbL), спрощені для огляду'
   ) INTO result FROM bounds b;
   IF jsonb_array_length(result->'regions')<>27 THEN RAISE EXCEPTION 'overview_unavailable'; END IF;
   IF octet_length(result::text)<=290000 THEN
     INSERT INTO public.ukraine_overview_cache(singleton,payload) VALUES(true,result);
     RETURN result;
   END IF;
 END LOOP;
 RAISE EXCEPTION 'overview_unavailable';
END $$;
REVOKE ALL ON FUNCTION public.build_ukraine_overview_cache() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.build_ukraine_overview_cache() TO service_role;

CREATE FUNCTION public.invalidate_ukraine_overview_cache()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('ukraine-overview-cache',0));
 DELETE FROM public.ukraine_overview_cache;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public.invalidate_ukraine_overview_cache() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER invalidate_ukraine_overview_cache AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.regions
 FOR EACH STATEMENT EXECUTE FUNCTION public.invalidate_ukraine_overview_cache();

CREATE FUNCTION public.get_ukraine_overview(p_user_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
 IF NOT ('map_all_ukraine'=ANY(public.get_pro_features(p_user_id))) THEN RAISE EXCEPTION 'pro_required'; END IF;
 SELECT payload INTO result FROM public.ukraine_overview_cache WHERE singleton;
 IF NOT FOUND THEN result:=public.build_ukraine_overview_cache(); END IF;
 -- Recheck current DB clock after an initial cache rebuild.
 IF NOT ('map_all_ukraine'=ANY(public.get_pro_features(p_user_id))) THEN RAISE EXCEPTION 'pro_required'; END IF;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.get_ukraine_overview(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_ukraine_overview(uuid) TO service_role;
