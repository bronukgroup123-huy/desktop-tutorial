-- ============================================================================
-- Ранкова розсилка про хвилі за розкладом бази (ADR-015 §15.8 п.19)
--   * розклад GitHub запізнюється на години, тож щохвилини з 07:15 до 10:00 за Києвом v1-wave-alerts кличе pg_cron;
--   * коли всіх перевірено, запитів немає; щоденний запуск GitHub лишається запасним і добирає решту;
--   * функція відповідає одразу, а людей перевіряє у фоні: pg_net не бере нових запитів, доки не завершено
--     попередні, а через нього ж щохвилини працює Наглядач.
-- Виклики не перетинаються: кожну людину беруть в оренду (wave_alert_lease). Ідемпотентна.
-- ============================================================================

-- Номер запиту або NULL, якщо зараз не час, усіх перевірено чи адресу сервера не налаштовано.
CREATE OR REPLACE FUNCTION public.wave_alert_tick(p_now TIMESTAMPTZ DEFAULT now())
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  kyiv CONSTANT TIMESTAMP := p_now AT TIME ZONE 'Europe/Kyiv';
  cfg RECORD;
BEGIN
  IF kyiv::time < TIME '07:15' OR kyiv::time >= TIME '10:00' THEN RETURN NULL; END IF;
  IF (public.wave_alert_remaining(kyiv::date) ->> 'waiting')::int = 0 THEN RETURN NULL; END IF;
  SELECT c.url, c.service_key INTO cfg FROM public.guardian_fn_config() c;
  IF cfg.url IS NULL OR cfg.service_key IS NULL THEN RETURN NULL; END IF;
  RETURN net.http_post(
    url := cfg.url || '/functions/v1/v1-wave-alerts',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-mr-server-key', cfg.service_key,
      'x-mr-background', '1'),
    body := '{}'::jsonb,
    timeout_milliseconds := 20000);
END;
$$;
COMMENT ON FUNCTION public.wave_alert_tick(TIMESTAMPTZ) IS 'Ранкова розсилка про хвилі: викликає лише pg_cron';
REVOKE ALL ON FUNCTION public.wave_alert_tick(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated, service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 04–07 UTC покриває 07:15–10:00 за Києвом і влітку, і взимку; точну межу тримає функція.
    PERFORM cron.schedule('wave-alerts', '* 4-7 * * *', 'SELECT public.wave_alert_tick()');
  END IF;
END $$;
