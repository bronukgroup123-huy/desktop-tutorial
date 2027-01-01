-- ============================================================================
-- Завдання розкладу, що кличуть функції, не тримають чергу pg_net (міграція 20270101140000)
--   * кожне таке завдання, крім самого Наглядача, просить роботу у фоні; нове без цього — помилка тесту;
--   * справжні команди звірки оплат і прибирання фото: адреса, ключ, заголовок; без налаштувань — нічого.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK, тож запити не надсилаються.
-- ============================================================================
BEGIN;
CREATE OR REPLACE FUNCTION public.guardian_fn_config() RETURNS TABLE (url TEXT, service_key TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $f$ SELECT 'http://test.invalid'::text, 'test-key'::text $f$;

DO $$
DECLARE names TEXT; expected RECORD; found_schedule TEXT; found_command TEXT; last_id BIGINT; q RECORD; n INT;
BEGIN
  SELECT string_agg(j.jobname, ', ') INTO names FROM cron.job j
  WHERE j.command ILIKE '%http_post%' AND j.jobname <> 'v1-guardian-tick' AND position('x-mr-background' IN j.command) = 0;
  IF names IS NOT NULL THEN RAISE EXCEPTION 'Test 1 failed: jobs hold the request queue: %', names; END IF;

  FOR expected IN SELECT * FROM (VALUES
    ('billing-reconcile', '*/2 * * * *', 'v1-billing-reconcile'),
    ('photo-cleanup', '17 3 * * *', 'v1-photo-cleanup')) AS v(name, schedule, fn) LOOP
    SELECT count(*), max(j.schedule), max(j.command) INTO n, found_schedule, found_command FROM cron.job j WHERE j.jobname = expected.name;
    IF n IS DISTINCT FROM 1 OR found_schedule IS DISTINCT FROM expected.schedule THEN
      RAISE EXCEPTION 'Test 2 failed: % has % jobs, schedule %', expected.name, n, found_schedule;
    END IF;
    SELECT coalesce(max(r.id), 0) INTO last_id FROM net.http_request_queue r;
    EXECUTE found_command;
    SELECT count(*) INTO n FROM net.http_request_queue r WHERE r.id > last_id;
    IF n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 3 failed: % sent % requests', expected.name, n; END IF;
    SELECT r.url, r.headers INTO q FROM net.http_request_queue r WHERE r.id > last_id;
    IF q.url IS DISTINCT FROM 'http://test.invalid/functions/v1/' || expected.fn
       OR q.headers ->> 'x-mr-server-key' IS DISTINCT FROM 'test-key' OR q.headers ->> 'x-mr-background' IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'Test 4 failed: % calls %', expected.name, q.url;
    END IF;
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.guardian_fn_config() RETURNS TABLE (url TEXT, service_key TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $f$ SELECT 'http://test.invalid'::text, NULL::text $f$;
DO $$
DECLARE job RECORD; last_id BIGINT; n INT;
BEGIN
  SELECT coalesce(max(r.id), 0) INTO last_id FROM net.http_request_queue r;
  FOR job IN SELECT j.command FROM cron.job j WHERE j.jobname IN ('billing-reconcile', 'photo-cleanup') LOOP EXECUTE job.command; END LOOP;
  SELECT count(*) INTO n FROM net.http_request_queue r WHERE r.id > last_id;
  IF n IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 5 failed: called without a key'; END IF;
  RAISE NOTICE 'background_jobs: OK';
END $$;
ROLLBACK;
