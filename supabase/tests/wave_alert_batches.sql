-- ============================================================================
-- Розсилка про хвилі частинами (міграція 20261231110000)
--   * кожну людину беруть раз; невдача — ще до двох спроб; наступного дня — знову;
--   * запізніла відповідь старої спроби нічого не змінює;
--   * без пристрою, зі вимкненими сповіщеннями чи без ділянок — не беруть; лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================
BEGIN;
DELETE FROM public.push_devices;
INSERT INTO auth.users (id, email)
SELECT ('d8000000-0000-4000-8000-00000000000' || i)::uuid, 'wave' || i || '@test.local' FROM generate_series(1, 5) i;
INSERT INTO public.push_devices (token, user_id, platform, wave_alerts)
SELECT 'wave-token-aaaaaaaaaaaaaa-' || i, ('d8000000-0000-4000-8000-00000000000' || i)::uuid, 'android', i <> 4 FROM generate_series(1, 5) i;
INSERT INTO public.push_devices (token, user_id, platform) VALUES ('wave-token-bbbbbbbbbbbbbb-1', 'd8000000-0000-4000-8000-000000000001', 'android');
INSERT INTO public.analysis_areas (user_id, region_id, slot, size_km, center)
SELECT ('d8000000-0000-4000-8000-00000000000' || i)::uuid, r.id, 1, 5, extensions.ST_PointOnSurface(r.polygon::extensions.geometry)::extensions.geography
FROM generate_series(1, 4) i, (SELECT id, polygon FROM public.regions ORDER BY id LIMIT 1) r; -- п'ятий — без ділянок

SET LOCAL ROLE service_role;
DO $$
DECLARE
  d CONSTANT DATE := '2026-11-15';
  u1 CONSTANT UUID := 'd8000000-0000-4000-8000-000000000001';
  n INTEGER; r RECORD; area UUID;
BEGIN
  IF public.wave_alert_remaining(d) <> '{"waiting":3,"failed":0}' THEN RAISE EXCEPTION 'Test 1 failed: %', public.wave_alert_remaining(d); END IF;
  SELECT count(*) INTO n FROM public.wave_alert_lease(d, 2);
  IF n <> 2 THEN RAISE EXCEPTION 'Test 2 failed: % leased', n; END IF;
  SELECT count(*) INTO n FROM public.wave_alert_lease(d, 10);
  IF n <> 1 THEN RAISE EXCEPTION 'Test 3 failed: leased twice (%)', n; END IF;
  SELECT count(*) INTO n FROM public.wave_alert_lease(d, 10);
  IF n <> 0 THEN RAISE EXCEPTION 'Test 4 failed: leased again (%)', n; END IF;

  -- двоє готові, перша людина — невдача
  PERFORM public.wave_alert_finish(p.user_id, d, 1::smallint, p.user_id <> u1) FROM public.wave_alert_progress p;
  IF public.wave_alert_remaining(d) <> '{"waiting":1,"failed":0}' THEN RAISE EXCEPTION 'Test 5 failed: %', public.wave_alert_remaining(d); END IF;
  FOR i IN 2..3 LOOP
    SELECT count(*) INTO n FROM public.wave_alert_lease(d, 10);
    IF n <> 0 THEN RAISE EXCEPTION 'Test 6 failed: retried without a pause'; END IF;
    UPDATE public.wave_alert_progress SET leased_until = now() - interval '1 second';
    SELECT * INTO r FROM public.wave_alert_lease(d, 10);
    IF r.user_id IS DISTINCT FROM u1 OR r.attempt <> i OR cardinality(r.tokens) <> 2 THEN RAISE EXCEPTION 'Test 7 failed: %', r; END IF;
    PERFORM public.wave_alert_finish(u1, d, (i - 1)::smallint, true); -- запізніла відповідь попередньої спроби
    IF (SELECT done FROM public.wave_alert_progress WHERE user_id = u1) THEN RAISE EXCEPTION 'Test 8 failed: stale finish'; END IF;
    PERFORM public.wave_alert_finish(u1, d, i::smallint, false);
  END LOOP;
  UPDATE public.wave_alert_progress SET leased_until = now() - interval '1 second';
  SELECT count(*) INTO n FROM public.wave_alert_lease(d, 10);
  IF n <> 0 OR public.wave_alert_remaining(d) <> '{"waiting":0,"failed":1}' THEN RAISE EXCEPTION 'Test 9 failed: % %', n, public.wave_alert_remaining(d); END IF;

  SELECT count(*), max(attempt) AS a INTO r FROM public.wave_alert_lease(d + 1, 10);
  IF r.count <> 3 OR r.a <> 1 THEN RAISE EXCEPTION 'Test 10 failed: next day %', r; END IF;
  SELECT count(*) INTO n FROM public.wave_alert_lease(d, 10);
  IF n <> 0 THEN RAISE EXCEPTION 'Test 11 failed: went back a day'; END IF;

  SELECT id INTO area FROM public.analysis_areas WHERE user_id = u1;
  IF public.wave_alert_sent(area, 'boletus_edulis', d) THEN RAISE EXCEPTION 'Test 12 failed'; END IF;
  PERFORM public.claim_wave_alert(area, 'boletus_edulis', d);
  IF NOT public.wave_alert_sent(area, 'boletus_edulis', d) THEN RAISE EXCEPTION 'Test 13 failed'; END IF;
END $$;
RESET ROLE;
DO $$
DECLARE fn TEXT; who TEXT;
BEGIN
  FOREACH who IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH fn IN ARRAY ARRAY['wave_alert_lease(date,integer)', 'wave_alert_finish(uuid,date,smallint,boolean)',
                              'wave_alert_remaining(date)', 'wave_alert_sent(uuid,text,date)'] LOOP
      IF has_function_privilege(who, 'public.' || fn, 'EXECUTE') THEN RAISE EXCEPTION 'Test 14 failed: % can call %', who, fn; END IF;
    END LOOP;
    IF has_table_privilege(who, 'public.wave_alert_progress', 'SELECT,INSERT,UPDATE,DELETE') THEN RAISE EXCEPTION 'Test 15 failed: %', who; END IF;
  END LOOP;
  RAISE NOTICE 'OK розсилка про хвилі частинами';
END $$;
ROLLBACK;
