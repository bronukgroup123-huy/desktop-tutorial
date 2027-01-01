-- ============================================================================
-- Ранковий розклад розсилки про хвилі (міграція 20270101120000)
--   * лише 07:15–10:00 за Києвом — однаково влітку й узимку — і лише поки є кого перевіряти;
--   * запит просить фонову роботу; без налаштованої адреси — нічого; клієнтам функція недоступна.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK, тож запити не надсилаються.
-- ============================================================================
BEGIN;
DELETE FROM public.push_devices;
INSERT INTO auth.users (id, email) VALUES ('d9000000-0000-4000-8000-000000000001', 'tick@test.local');
INSERT INTO public.push_devices (token, user_id, platform, wave_alerts)
VALUES ('tick-token-aaaaaaaaaaaaaa-1', 'd9000000-0000-4000-8000-000000000001', 'android', true);
INSERT INTO public.analysis_areas (user_id, region_id, slot, size_km, center)
SELECT 'd9000000-0000-4000-8000-000000000001', r.id, 1, 5, extensions.ST_PointOnSurface(r.polygon::extensions.geometry)::extensions.geography
FROM (SELECT id, polygon FROM public.regions ORDER BY id LIMIT 1) r;

CREATE OR REPLACE FUNCTION public.guardian_fn_config() RETURNS TABLE (url TEXT, service_key TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $f$ SELECT 'http://test.invalid'::text, 'test-key'::text $f$;

DO $$
DECLARE t TEXT; id BIGINT; q RECORD; job RECORD;
BEGIN
  -- взимку UTC+2, влітку UTC+3; секунда до початку й рівно кінець — уже ні
  FOREACH t IN ARRAY ARRAY['2027-01-15 05:14:59+00', '2027-01-15 08:00:00+00', '2027-07-15 04:14:59+00', '2027-07-15 07:00:00+00', '2027-01-15 20:00:00+00'] LOOP
    IF public.wave_alert_tick(t::timestamptz) IS NOT NULL THEN RAISE EXCEPTION 'Test 1 failed: called at %', t; END IF;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['2027-01-15 05:15:00+00', '2027-01-15 07:59:59+00', '2027-07-15 04:15:00+00', '2027-07-15 06:59:59+00'] LOOP
    id := public.wave_alert_tick(t::timestamptz);
    IF id IS NULL THEN RAISE EXCEPTION 'Test 2 failed: not called at %', t; END IF;
  END LOOP;

  SELECT r.url, r.headers INTO q FROM net.http_request_queue r WHERE r.id = (SELECT max(x.id) FROM net.http_request_queue x);
  IF q.url IS DISTINCT FROM 'http://test.invalid/functions/v1/v1-wave-alerts'
     OR q.headers ->> 'x-mr-server-key' IS DISTINCT FROM 'test-key' OR q.headers ->> 'x-mr-background' IS DISTINCT FROM '1' THEN
    RAISE EXCEPTION 'Test 3 failed: %', q.url;
  END IF;

  -- людина в роботі — ще не кінець; перевірена — більше не кличемо; наступного ранку — знову
  PERFORM public.wave_alert_lease('2027-01-15', 5);
  IF public.wave_alert_tick('2027-01-15 06:00:00+00') IS NULL THEN RAISE EXCEPTION 'Test 4 failed: stopped too early'; END IF;
  PERFORM public.wave_alert_finish('d9000000-0000-4000-8000-000000000001', '2027-01-15', 1::smallint, true);
  IF public.wave_alert_tick('2027-01-15 06:01:00+00') IS NOT NULL THEN RAISE EXCEPTION 'Test 5 failed: called with nobody left'; END IF;
  IF public.wave_alert_tick('2027-01-16 06:00:00+00') IS NULL THEN RAISE EXCEPTION 'Test 6 failed: next day'; END IF;

  SELECT count(*) AS n, max(j.schedule) AS schedule, max(j.command) AS command INTO job FROM cron.job j WHERE j.jobname = 'wave-alerts';
  IF (job.n, job.schedule, job.command) IS DISTINCT FROM (1::bigint, '* 4-7 * * *'::text, 'SELECT public.wave_alert_tick()'::text) THEN
    RAISE EXCEPTION 'Test 7 failed: %', job;
  END IF;

  FOREACH t IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
    IF has_function_privilege(t, 'public.wave_alert_tick(timestamptz)', 'EXECUTE') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 8 failed: %', t; END IF;
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.guardian_fn_config() RETURNS TABLE (url TEXT, service_key TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $f$ SELECT 'http://test.invalid'::text, NULL::text $f$;
DO $$
BEGIN
  IF public.wave_alert_tick('2027-01-16 06:00:00+00') IS NOT NULL THEN RAISE EXCEPTION 'Test 9 failed: called without a key'; END IF;
  RAISE NOTICE 'wave_alerts_schedule: OK';
END $$;
ROLLBACK;
