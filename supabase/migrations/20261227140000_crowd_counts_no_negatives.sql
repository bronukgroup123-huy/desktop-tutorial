-- ============================================================================
-- Прогноз не знижують звіти людей: «негативних звітів» ніхто не створює, а відповідь «не знайшли» прогнозу
-- не змінює (ADR-019 §19.9). crowd_counts більше не повертає 'negatives'; решта — без змін.
-- Попередня версія серверних функцій читає відсутнє поле як нуль, тож порядок оновлення неважливий.
-- Колонка mushroom_picks.is_negative лишається: рядок із нею знахідкою не вважається.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.crowd_counts(
  p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_radius_m INT, p_since TIMESTAMPTZ
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ),
  near AS (
    SELECT p.user_id, p.species_id, p.verification_status, p.is_negative
    FROM public.mushroom_picks p, here
    WHERE p.deleted_at IS NULL
      AND p.created_at >= p_since
      AND extensions.ST_DWithin(p.geom, here.g, least(greatest(p_radius_m, 100), 50000))
  )
  SELECT jsonb_build_object(
    'verified', coalesce((
      SELECT jsonb_object_agg(species_id, n) FROM (
        SELECT species_id, count(DISTINCT user_id) AS n FROM near
        WHERE verification_status = 'verified' AND NOT coalesce(is_negative, false) AND species_id IS NOT NULL
        GROUP BY species_id
      ) s
    ), '{}'::jsonb)
  );
$$;
