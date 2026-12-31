-- ============================================================================
-- Одночасні запити: ділянка прогнозу й щоденні сповіщення про хвилі
--   * drop_empty_analysis_area — прибрати нову ділянку, лише якщо прогнозу в ній ще немає;
--   * wave_alert_device_ok — безпосередньо перед надсиланням: телефон досі цієї людини і згода чинна;
--   * drop_push_device_of — недійсний токен прибирається лише в того, кому надсилали;
--   * остання спроба, яка ще триває, не рахується невдалою.
-- Старі функції лишаються для сервера, який ще працює під час оновлення. Лише service_role. Ідемпотентна.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.drop_empty_analysis_area(p_user_id UUID, p_area_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH d AS (
    DELETE FROM public.analysis_areas
    WHERE id = p_area_id AND user_id = p_user_id AND last_result IS NULL
    RETURNING 1
  )
  SELECT EXISTS (SELECT 1 FROM d);
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_device_ok(p_user_id UUID, p_token TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.push_devices d
                 WHERE d.token = p_token AND d.user_id = p_user_id AND d.wave_alerts);
$$;

CREATE OR REPLACE FUNCTION public.drop_push_device_of(p_user_id UUID, p_token TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  DELETE FROM public.push_devices WHERE token = p_token AND user_id = p_user_id;
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_finish(p_user_id UUID, p_day DATE, p_attempt SMALLINT, p_ok BOOLEAN)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  -- після третьої спроби чекати нічого: оренда закінчується одразу
  UPDATE public.wave_alert_progress
  SET done = p_ok, leased_until = CASE WHEN attempts >= 3 THEN now() ELSE now() + interval '1 minute' END
  WHERE user_id = p_user_id AND day = p_day AND attempts = p_attempt AND NOT done;
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_remaining(p_day DATE)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'waiting', count(*) FILTER (WHERE p.user_id IS NULL OR p.day < p_day
      OR (p.day = p_day AND NOT p.done AND (p.attempts < 3 OR p.leased_until > now()))),
    'failed', count(*) FILTER (WHERE p.day = p_day AND NOT p.done AND p.attempts >= 3 AND p.leased_until <= now()))
  FROM (SELECT DISTINCT d.user_id FROM public.push_devices d WHERE d.wave_alerts) u
  LEFT JOIN public.wave_alert_progress p ON p.user_id = u.user_id
  WHERE EXISTS (SELECT 1 FROM public.analysis_areas a WHERE a.user_id = u.user_id);
$$;

DO $$
DECLARE fn TEXT;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.drop_empty_analysis_area(UUID, UUID)',
    'public.wave_alert_device_ok(UUID, TEXT)',
    'public.drop_push_device_of(UUID, TEXT)',
    'public.wave_alert_finish(UUID, DATE, SMALLINT, BOOLEAN)',
    'public.wave_alert_remaining(DATE)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END $$;
