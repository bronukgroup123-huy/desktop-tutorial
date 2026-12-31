-- ============================================================================
-- Сповіщення «Почалась хвиля» частинами і з повтором після збою
--   * wave_alert_progress — кого сьогодні вже перевірено: виклик бере наступних кількох людей в оренду,
--     тож час одного виклику не залежить від кількості людей, а паралельні виклики не перетинаються;
--   * невдача (погода, база, push) — та сама людина ще раз, до трьох спроб за день;
--   * хвиля стає «надісланою» лише після того, як push прийнято (wave_alert_sent → надсилання → claim_wave_alert).
-- wave_alert_targets() лишається для функції, яка ще працює під час оновлення.
-- Лише service_role. Ідемпотентна.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.wave_alert_progress (
  user_id UUID PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  day DATE NOT NULL,
  attempts SMALLINT NOT NULL DEFAULT 1,
  leased_until TIMESTAMPTZ NOT NULL,
  done BOOLEAN NOT NULL DEFAULT false
);
COMMENT ON TABLE public.wave_alert_progress IS 'Щоденна розсилка про хвилі: кого вже перевірено сьогодні (службова, лише сервер)';
ALTER TABLE public.wave_alert_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wave_alert_progress FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.wave_alert_progress FROM PUBLIC, anon, authenticated;

-- Наступні люди на сьогодні. Першими — кого найдовше не перевіряли, повтори — наприкінці.
CREATE OR REPLACE FUNCTION public.wave_alert_lease(p_day DATE, p_limit INTEGER)
RETURNS TABLE (user_id UUID, tokens TEXT[], attempt SMALLINT)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH next AS (
    SELECT u.user_id
    FROM (SELECT DISTINCT d.user_id FROM public.push_devices d WHERE d.wave_alerts) u
    LEFT JOIN public.wave_alert_progress p ON p.user_id = u.user_id
    WHERE EXISTS (SELECT 1 FROM public.analysis_areas a WHERE a.user_id = u.user_id)
      AND (p.user_id IS NULL OR p.day < p_day
           OR (p.day = p_day AND NOT p.done AND p.attempts < 3 AND p.leased_until <= now()))
    ORDER BY p.day NULLS FIRST, u.user_id
    LIMIT least(greatest(p_limit, 0), 50)
  ), taken AS (
    INSERT INTO public.wave_alert_progress AS w (user_id, day, attempts, leased_until, done)
    SELECT n.user_id, p_day, 1, now() + interval '10 minutes', false FROM next n
    ON CONFLICT ON CONSTRAINT wave_alert_progress_pkey DO UPDATE
      SET day = EXCLUDED.day,
          attempts = CASE WHEN w.day < EXCLUDED.day THEN 1 ELSE w.attempts + 1 END,
          leased_until = EXCLUDED.leased_until,
          done = false
      -- інший виклик міг узяти людину між вибіркою і записом
      WHERE w.day < EXCLUDED.day
         OR (w.day = EXCLUDED.day AND NOT w.done AND w.attempts < 3 AND w.leased_until <= now())
    RETURNING w.user_id, w.attempts
  )
  SELECT t.user_id, array_agg(d.token ORDER BY d.updated_at DESC), t.attempts
  FROM taken t JOIN public.push_devices d ON d.user_id = t.user_id AND d.wave_alerts
  GROUP BY t.user_id, t.attempts;
$$;

-- Людину перевірено; false — ще раз за хвилину. Запізніла відповідь старої спроби нічого не змінює.
CREATE OR REPLACE FUNCTION public.wave_alert_finish(p_user_id UUID, p_day DATE, p_attempt SMALLINT, p_ok BOOLEAN)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE public.wave_alert_progress
  SET done = p_ok, leased_until = now() + interval '1 minute'
  WHERE user_id = p_user_id AND day = p_day AND attempts = p_attempt AND NOT done;
$$;

-- waiting — кого ще перевіряти сьогодні; failed — усі три спроби невдалі.
CREATE OR REPLACE FUNCTION public.wave_alert_remaining(p_day DATE)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'waiting', count(*) FILTER (WHERE p.user_id IS NULL OR p.day < p_day OR (p.day = p_day AND NOT p.done AND p.attempts < 3)),
    'failed', count(*) FILTER (WHERE p.day = p_day AND NOT p.done AND p.attempts >= 3))
  FROM (SELECT DISTINCT d.user_id FROM public.push_devices d WHERE d.wave_alerts) u
  LEFT JOIN public.wave_alert_progress p ON p.user_id = u.user_id
  WHERE EXISTS (SELECT 1 FROM public.analysis_areas a WHERE a.user_id = u.user_id);
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_sent(p_area_id UUID, p_species TEXT, p_wave_start DATE)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.wave_alerts w
                 WHERE w.area_id = p_area_id AND w.species = p_species AND w.wave_start = p_wave_start);
$$;

DO $$
DECLARE fn TEXT;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.wave_alert_lease(DATE, INTEGER)',
    'public.wave_alert_finish(UUID, DATE, SMALLINT, BOOLEAN)',
    'public.wave_alert_remaining(DATE)',
    'public.wave_alert_sent(UUID, TEXT, DATE)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END $$;
