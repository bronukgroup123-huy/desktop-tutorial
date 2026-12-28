-- ============================================================================
-- Прибираємо mushroom_picks.is_negative: негативних звітів немає, колонку ніхто не пише й не читає (ADR-019 §19.9).
-- Якщо всупереч цьому є рядок із true — міграція зупиняється й нічого не змінює: такий рядок став би знахідкою.
-- ============================================================================

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.mushroom_picks WHERE is_negative) THEN
    RAISE EXCEPTION 'mushroom_picks.is_negative is in use';
  END IF;
END $$;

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
    SELECT p.user_id, p.species_id, p.verification_status
    FROM public.mushroom_picks p, here
    WHERE p.deleted_at IS NULL
      AND p.created_at >= p_since
      AND extensions.ST_DWithin(p.geom, here.g, least(greatest(p_radius_m, 100), 50000))
  )
  SELECT jsonb_build_object(
    'verified', coalesce((
      SELECT jsonb_object_agg(species_id, n) FROM (
        SELECT species_id, count(DISTINCT user_id) AS n FROM near
        WHERE verification_status = 'verified' AND species_id IS NOT NULL
        GROUP BY species_id
      ) s
    ), '{}'::jsonb)
  );
$$;

ALTER TABLE public.mushroom_picks DROP COLUMN is_negative;
