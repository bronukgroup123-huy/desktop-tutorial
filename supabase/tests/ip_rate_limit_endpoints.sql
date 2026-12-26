-- ============================================================================
-- Регресія: лічильник ліміту запитів приймає всі v1-ендпоінти (інакше після SEC-003 кожен
-- запит застосунку отримує 503 rate_limit_unavailable).
-- ============================================================================
DO $$
DECLARE
  e text;
  n int;
  w timestamptz := date_trunc('minute', now());
BEGIN
  FOREACH e IN ARRAY ARRAY['forecast', 'picks', 'regions', 'catalog', 'v1-me', 'v1-analysis', 'v1-picks',
                           'v1-forecast', 'v1-forest-zones', 'v1-friends', 'v1-guardian', 'v1-regions',
                           'v1-app-config', 'v1-air-alerts']
  LOOP
    SELECT count INTO n FROM public.check_and_increment_ip_rate_limit('203.0.113.7', e, w, 60);
    IF n IS DISTINCT FROM 1 THEN
      RAISE EXCEPTION 'FAIL перший запит до % — лічильник %, очікувалось 1', e, n;
    END IF;
    SELECT count INTO n FROM public.check_and_increment_ip_rate_limit('203.0.113.7', e, w, 60);
    IF n IS DISTINCT FROM 2 THEN
      RAISE EXCEPTION 'FAIL другий запит до % — лічильник %, очікувалось 2', e, n;
    END IF;
  END LOOP;
  -- довільний рядок у таблицю не потрапляє
  BEGIN
    PERFORM public.check_and_increment_ip_rate_limit('203.0.113.7', 'DROP TABLE x;', w, 60);
    RAISE EXCEPTION 'FAIL прийнято некоректну назву ендпоінта';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;
  DELETE FROM public.ip_rate_limit WHERE ip = '203.0.113.7';
  RAISE NOTICE 'OK ліміт запитів працює для старих і v1-ендпоінтів';
END;
$$;

-- лічильники не зберігаються безстроково (20261226100000)
DO $$
DECLARE cmd TEXT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN RETURN; END IF;
  SELECT command INTO cmd FROM cron.job WHERE jobname = 'rate-limit-cleanup' AND active;
  IF cmd IS NULL THEN RAISE EXCEPTION 'rate-limit-cleanup is not scheduled'; END IF;
  INSERT INTO public.ip_rate_limit (ip, endpoint, window_start) VALUES
    ('203.0.113.8', 'v1-me', now() - INTERVAL '25 hours'), ('203.0.113.9', 'v1-me', now());
  EXECUTE cmd;
  IF EXISTS (SELECT 1 FROM public.ip_rate_limit WHERE ip = '203.0.113.8')
     OR NOT EXISTS (SELECT 1 FROM public.ip_rate_limit WHERE ip = '203.0.113.9') THEN
    RAISE EXCEPTION 'rate-limit-cleanup removed the wrong rows';
  END IF;
  DELETE FROM public.ip_rate_limit WHERE ip = '203.0.113.9';
END $$;
