-- ============================================================================
-- Зсув публічної точки — у межах того самого лісу (ADR-019 §19.6)
-- Сам зсув рахує функція v1-picks за контуром лісу з телефону. База віддає їй зсуви, які автор уже має
-- поруч: без цього кілька точок одного місця з різними зсувами дозволили б «усереднити» справжнє
-- (ADR-018 §18.5). Показані місця чинних точок не змінюються — друге місце тієї самої точки теж її видає.
-- Стара pick_display_from_neighbour лишається для функції, яка ще працює під час оновлення.
-- Ідемпотентна.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.pick_neighbour_displays(
  p_user_id UUID, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_pick_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ), known AS (
    SELECT s.distance_m, s.azimuth, p.geom, p.created_at, p.id, extensions.ST_Distance(p.geom, here.g) AS away,
           p.id IS NOT DISTINCT FROM p_pick_id AS own
    FROM here, public.mushroom_picks p
    JOIN public.pick_shifts s ON s.pick_id = p.id
    WHERE p.user_id = p_user_id AND extensions.ST_DWithin(p.geom, here.g, 500)
  ), distinct_shifts AS (
    -- той самий зсув у сусідів різниться на частки метра через округлення координат
    SELECT DISTINCT ON (round((k.distance_m / 10)::numeric), round((k.azimuth * 20)::numeric)) k.*
    FROM known k WHERE NOT k.own
    ORDER BY round((k.distance_m / 10)::numeric), round((k.azimuth * 20)::numeric), k.away, k.created_at, k.id
  ), picked AS (
    SELECT * FROM (SELECT * FROM known WHERE own LIMIT 1) o
    UNION ALL
    SELECT * FROM (SELECT * FROM distinct_shifts ORDER BY away, created_at, id LIMIT 5) n
  ), moved AS (
    SELECT p.*, extensions.ST_Project(here.g, p.distance_m, p.azimuth)::extensions.geometry AS d,
           extensions.ST_Project(p.geom, p.distance_m, p.azimuth)::extensions.geometry AS label
    FROM picked p, here
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'lat', round(extensions.ST_Y(d)::numeric, 6), 'lng', round(extensions.ST_X(d)::numeric, 6),
    'label_lat', round(extensions.ST_Y(label)::numeric, 6), 'label_lng', round(extensions.ST_X(label)::numeric, 6),
    'shift_m', round(distance_m::numeric, 1), 'own', own
  ) ORDER BY own DESC, away, created_at, id), '[]'::jsonb)
  FROM moved;
$$;
COMMENT ON FUNCTION public.pick_neighbour_displays(UUID, DOUBLE PRECISION, DOUBLE PRECISION, UUID)
  IS 'Де показати нову публічну точку зі зсувами, які автор уже має в межах 500 м, і де самі ті мітки (лише для сервера)';
REVOKE ALL ON FUNCTION public.pick_neighbour_displays(UUID, DOUBLE PRECISION, DOUBLE PRECISION, UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pick_neighbour_displays(UUID, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO service_role;
