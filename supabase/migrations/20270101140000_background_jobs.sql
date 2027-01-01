-- ============================================================================
-- Звірка оплат і прибирання фото — у фоні, як розсилка про хвилі
--   * pg_net не бере нових запитів, доки не завершено попередні, а через ту саму чергу щохвилини працює Наглядач;
--     досі ці два завдання могли тримати її до 50 секунд;
--   * `x-mr-background: 1`: функція відповідає одразу, а працює після відповіді. Час і адреси — ті самі.
-- Ідемпотентна: cron.schedule з тією самою назвою оновлює завдання. Попередня версія функцій заголовок ігнорує.
-- ============================================================================
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN RETURN; END IF;

  PERFORM cron.schedule('billing-reconcile', '*/2 * * * *', $job$
    SELECT net.http_post(
      url := cfg.url || '/functions/v1/v1-billing-reconcile',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-mr-server-key', cfg.service_key,
        'x-mr-background', '1'),
      body := '{}'::jsonb,
      timeout_milliseconds := 20000)
    FROM public.guardian_fn_config() AS cfg
    WHERE cfg.url IS NOT NULL AND cfg.service_key IS NOT NULL;
  $job$);

  PERFORM cron.schedule('photo-cleanup', '17 3 * * *', $job$
    SELECT net.http_post(
      url := cfg.url || '/functions/v1/v1-photo-cleanup',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-mr-server-key', cfg.service_key,
        'x-mr-background', '1'),
      body := '{}'::jsonb,
      timeout_milliseconds := 20000)
    FROM public.guardian_fn_config() AS cfg
    WHERE cfg.url IS NOT NULL AND cfg.service_key IS NOT NULL;
  $job$);
END $$;
