-- ============================================================================
-- Після «Я вдома» треку на сервері немає; зсув публічної точки сталий
--   * точки шляху, що прийшли водночас із завершенням походу або після нього, не зберігаються (ADR-022 §22.2);
--   * «Знайшли?» після походу з Наглядачем: похід упізнаємо за маршрутом, бо треку вже немає (ADR-014);
--   * точку сховали й опублікували знову — її показане місце те саме (ADR-018 §18.5).
-- Ідемпотентна. Чинні похід і точки не змінює; прибирає лише залишки треку вже закритих походів.
-- ============================================================================

-- ─── Трек закритого походу ─────────────────────────────────────────────────
-- FOR SHARE: або точка збережена до закриття (і закриття її видалить), або похід уже закритий — і її не беремо.
CREATE OR REPLACE FUNCTION public.hike_points_only_open()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_status TEXT;
BEGIN
  SELECT h.status INTO v_status FROM public.hikes h WHERE h.id = NEW.hike_id FOR SHARE;
  IF v_status = 'closed' THEN RETURN NULL; END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.hike_points_only_open() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS hike_points_only_open ON public.hike_points;
CREATE TRIGGER hike_points_only_open
  BEFORE INSERT ON public.hike_points
  FOR EACH ROW EXECUTE FUNCTION public.hike_points_only_open();

-- Останнє місце закритого походу не повертається й тоді, коли його дописує запізнілий запит.
CREATE OR REPLACE FUNCTION public.hikes_closed_no_place()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.last_lat := NULL;
  NEW.last_lng := NULL;
  NEW.last_accuracy := NULL;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.hikes_closed_no_place() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS hikes_closed_no_place ON public.hikes;
CREATE TRIGGER hikes_closed_no_place
  BEFORE UPDATE ON public.hikes
  FOR EACH ROW WHEN (NEW.status = 'closed' AND OLD.status = 'closed')
  EXECUTE FUNCTION public.hikes_closed_no_place();

DELETE FROM public.hike_points p USING public.hikes h WHERE h.id = p.hike_id AND h.status = 'closed';
UPDATE public.hikes SET last_lat = NULL, last_lng = NULL, last_accuracy = NULL
WHERE status = 'closed' AND (last_lat IS NOT NULL OR last_lng IS NOT NULL OR last_accuracy IS NOT NULL);

-- ─── «Знайшли?» після походу з Наглядачем ──────────────────────────────────
-- Трек видаляє «Я вдома», тому місце відгуку звіряємо з маршрутом: до 5 км від нього й ще не далі, ніж людина пройшла.
CREATE OR REPLACE FUNCTION public.trip_feedback_context(
  p_user_id UUID, p_day DATE, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION
)
RETURNS TABLE (source TEXT, area_id UUID, hike_id UUID, title TEXT, predicted_level TEXT, predicted_species TEXT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ),
  fv AS (
    SELECT 'forecast'::TEXT AS source, v.area_id, NULL::UUID AS hike_id, v.title,
           d->>'level' AS predicted_level, d->>'species' AS predicted_species, 1 AS prio, v.viewed_on
    FROM public.forecast_views v
    CROSS JOIN here
    CROSS JOIN LATERAL jsonb_array_elements(v.days) d
    WHERE v.user_id = p_user_id
      AND v.viewed_on BETWEEN p_day - 3 AND p_day
      AND d->>'date' = p_day::TEXT
      AND extensions.ST_DWithin(v.center, here.g, 5000 + v.size_km * 500)
  ),
  hk AS (
    SELECT 'hike'::TEXT, NULL::UUID, h.id, NULL::TEXT, NULL::TEXT, NULL::TEXT, 2, p_day
    FROM public.hikes h CROSS JOIN here
    WHERE h.owner_id = p_user_id
      AND h.status = 'closed'
      AND h.closed_at > now() - INTERVAL '12 hours'
      AND EXISTS (
        SELECT 1 FROM jsonb_array_elements(h.route) p
        WHERE extensions.ST_DWithin(
          extensions.ST_SetSRID(extensions.ST_MakePoint((p->>'lng')::float8, (p->>'lat')::float8), 4326)::extensions.geography,
          here.g, 5000 + LEAST(COALESCE(h.walked_m, 0), 10000))
      )
  )
  SELECT source, area_id, hike_id, title, predicted_level, predicted_species
  FROM (SELECT * FROM fv UNION ALL SELECT * FROM hk) c
  ORDER BY prio, viewed_on DESC
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.trip_feedback_context(UUID, DATE, DOUBLE PRECISION, DOUBLE PRECISION)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trip_feedback_context(UUID, DATE, DOUBLE PRECISION, DOUBLE PRECISION)
  TO service_role;

-- ─── Сталий зсув публічної точки ───────────────────────────────────────────
-- Зсув кожної точки, яка хоч раз була публічною. Лише для сервера: зі зсувом видно справжнє місце.
CREATE TABLE IF NOT EXISTS public.pick_shifts (
  pick_id UUID PRIMARY KEY REFERENCES public.mushroom_picks(id) ON DELETE CASCADE,
  distance_m DOUBLE PRECISION NOT NULL CHECK (distance_m > 0),
  azimuth DOUBLE PRECISION NOT NULL
);
ALTER TABLE public.pick_shifts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pick_shifts FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.pick_shifts TO service_role;

CREATE OR REPLACE FUNCTION public.remember_pick_shift()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.pick_shifts (pick_id, distance_m, azimuth)
  SELECT NEW.id, extensions.ST_Distance(NEW.geom, NEW.display_geom), extensions.ST_Azimuth(NEW.geom, NEW.display_geom)
  WHERE extensions.ST_Distance(NEW.geom, NEW.display_geom) > 0
  ON CONFLICT (pick_id) DO NOTHING;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.remember_pick_shift() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS mushroom_picks_remember_shift ON public.mushroom_picks;
CREATE TRIGGER mushroom_picks_remember_shift
  AFTER INSERT OR UPDATE OF display_geom ON public.mushroom_picks
  FOR EACH ROW WHEN (NEW.display_geom IS NOT NULL)
  EXECUTE FUNCTION public.remember_pick_shift();

INSERT INTO public.pick_shifts (pick_id, distance_m, azimuth)
SELECT p.id, extensions.ST_Distance(p.geom, p.display_geom), extensions.ST_Azimuth(p.geom, p.display_geom)
FROM public.mushroom_picks p
WHERE p.display_geom IS NOT NULL AND extensions.ST_Distance(p.geom, p.display_geom) > 0
ON CONFLICT (pick_id) DO NOTHING;

-- Найближча (до 500 м) точка автора, яка вже мала зсув, — і сама ця точка, і схована, і видалена.
CREATE OR REPLACE FUNCTION public.pick_display_from_neighbour(
  p_user_id UUID,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ), near AS (
    SELECT here.g, s.distance_m, s.azimuth
    FROM here, public.mushroom_picks p
    JOIN public.pick_shifts s ON s.pick_id = p.id
    WHERE p.user_id = p_user_id AND extensions.ST_DWithin(p.geom, here.g, 500)
    ORDER BY extensions.ST_Distance(p.geom, here.g), p.created_at, p.id
    LIMIT 1
  ), moved AS (
    SELECT extensions.ST_Project(g, distance_m, azimuth)::extensions.geometry AS d FROM near
  )
  SELECT jsonb_build_object('lat', round(extensions.ST_Y(d)::numeric, 6), 'lng', round(extensions.ST_X(d)::numeric, 6))
  FROM moved;
$$;
REVOKE ALL ON FUNCTION public.pick_display_from_neighbour(UUID, DOUBLE PRECISION, DOUBLE PRECISION)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pick_display_from_neighbour(UUID, DOUBLE PRECISION, DOUBLE PRECISION) TO service_role;
