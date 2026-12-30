-- Stage 5c: expose extended weather and maps.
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
                 'guardians_3','region_change_once','picks_pro_limit','second_region','badge_premium','compare_areas','weather_maps']::text[]
    ELSE ARRAY[]::text[] END;
$$;


CREATE FUNCTION public.assert_weather_map_access(p_user_id uuid,p_area_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  PERFORM public.assert_analysis_region(p_user_id,p_area_id);
  IF NOT ('weather_maps'=ANY(public.get_pro_features(p_user_id))) THEN RAISE EXCEPTION 'pro_required'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.assert_weather_map_access(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.assert_weather_map_access(uuid,uuid) TO service_role;

-- Forest detail is always derived from the caller's stored area and current region.
-- No client coordinates, region id, or grid size can influence this service RPC.
CREATE FUNCTION public.get_analysis_forest_grid(p_user_id uuid,p_area_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.analysis_areas%ROWTYPE;
  bounds jsonb; n int; west double precision; east double precision; south double precision; north double precision;
  dx double precision; dy double precision; cells jsonb;
BEGIN
  PERFORM public.assert_weather_map_access(p_user_id,p_area_id);
  SELECT * INTO a FROM public.analysis_areas WHERE user_id=p_user_id AND id=p_area_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'pro_required'; END IF;
  n:=CASE a.size_km WHEN 5 THEN 3 ELSE 5 END;
  -- Same geodesic square and bounding box as analyze_area_forest.
  west:=extensions.ST_X(extensions.ST_Project(a.center,a.size_km*500.0,radians(270))::extensions.geometry);
  south:=extensions.ST_Y(extensions.ST_Project(a.center,a.size_km*500.0,radians(180))::extensions.geometry);
  east:=extensions.ST_X(extensions.ST_Project(a.center,a.size_km*500.0,radians(90))::extensions.geometry);
  north:=extensions.ST_Y(extensions.ST_Project(a.center,a.size_km*500.0,radians(0))::extensions.geometry);
  bounds:=jsonb_build_array(west,south,east,north);
  dx:=(east-west)/n; dy:=(north-south)/n;
  WITH grid AS (
    SELECT i, extensions.ST_MakeEnvelope(west+(i%n)*dx,north-(i/n+1)*dy,
      west+(i%n+1)*dx,north-(i/n)*dy,4326) AS env
    FROM generate_series(0,n*n-1) i
  ), parts AS (
    SELECT g.i,f.forest_type::text AS forest_type,f.stand_age_years,
      extensions.ST_Area(extensions.ST_ClipByBox2D(f.polygon,g.env::extensions.box2d)::extensions.geography)/1e6 AS km2
    FROM grid g JOIN public.forest_zones f ON f.region_id=a.region_id
      AND f.polygon OPERATOR(extensions.&&) g.env
  ), dominant AS (
    SELECT i,forest_type,sum(km2) AS km2,
      sum(stand_age_years*km2) FILTER (WHERE stand_age_years IS NOT NULL)
      /NULLIF(sum(km2) FILTER(WHERE stand_age_years IS NOT NULL),0) AS age
    FROM parts WHERE km2>0 GROUP BY i,forest_type
  ), ranked AS (
    SELECT *,row_number() OVER(PARTITION BY i ORDER BY km2 DESC,forest_type NULLS LAST) AS r FROM dominant
  )
  SELECT jsonb_agg(jsonb_build_object('index',g.i,'forest_type',d.forest_type,
    'forest_km2',coalesce(d.km2,0),'stand_age_years',d.age) ORDER BY g.i)
  INTO cells FROM grid g LEFT JOIN ranked d ON d.i=g.i AND d.r=1;
  RETURN jsonb_build_object('bbox',bounds,'forest',cells);
END $$;
REVOKE ALL ON FUNCTION public.get_analysis_forest_grid(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_analysis_forest_grid(uuid,uuid) TO service_role;

CREATE INDEX weather_cache_grid_expiry_idx ON public.weather_cache(fetched_at) WHERE cell_key LIKE 'grid:%';

-- Exact-area weather rows can contain finer coordinates than the old coarse grid.
-- Keep only short-lived service-side cache entries; no saved user results or user identifiers.
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron') THEN
   PERFORM cron.schedule('analysis-weather-grid-cleanup','43 * * * *',
     $job$DELETE FROM public.weather_cache WHERE cell_key LIKE 'grid:%' AND fetched_at<now()-interval '48 hours'$job$);
 END IF;
END $$;
