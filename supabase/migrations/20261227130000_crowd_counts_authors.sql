-- ============================================================================
-- Прогноз і знахідки спільноти: рахуємо людей, а не точки (рішення PO 2026-12-27)
--   Рівень виду піднімають підтверджені знахідки щонайменше трьох різних авторів за 7 днів поруч із ділянкою.
--   Кілька точок одного автора — один голос. Поріг (3) — у рушії, _shared/forecast/crowd.ts.
-- ============================================================================

-- 'verified' — скільки різних авторів підтверджених знахідок, за видом.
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
    ), '{}'::jsonb),
    'negatives', (SELECT count(*) FROM near WHERE coalesce(is_negative, false))
  );
$$;

-- «Навчання»: пояснення до питань — як є насправді (data/quiz/app.json).
UPDATE public.quiz_questions SET updated_at = now(), explanation = 'Відгуки показують, як часто прогноз збувається саме для вас. Неправда псує цю статистику — і ви самі не знатимете, чи можна прогнозу вірити.'
WHERE id = 'app_lie_yes';
UPDATE public.quiz_questions SET updated_at = now(), explanation = 'Прогноз піднімають погода й підтверджені знахідки того самого гриба щонайменше від трьох різних людей у радіусі 10 км за тиждень. Приватні точки ніхто не перевіряє, а скільки разів ви відкриваєте прогноз — не важливо.'
WHERE id = 'app_multi_up';
