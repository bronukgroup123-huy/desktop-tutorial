-- ============================================================================
-- Друга звірка (міграція 20261231160000)
--   * скасований старт не створює походу, навіть якщо запит дійшов пізніше; наявний похід закривається;
--   * запізніла невдача старої спроби не звільняє рядок нової, «прийнято» зараховується, скасоване — ні;
--   * ділянка й списання — разом або ніяк; повернення — тому дню; використану ділянку не прибираємо;
--   * бронь хвилі знімається; усе — лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('c9000000-0000-4000-8000-000000000001', 'cr-owner@test.local'),
  ('c9000000-0000-4000-8000-000000000002', 'cr-guard@test.local');
UPDATE public.users SET home_region_id = (SELECT min(id) FROM public.regions) WHERE id = 'c9000000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
INSERT INTO public.friendships (user_a, user_b, status, requested_by) VALUES
  ('c9000000-0000-4000-8000-000000000001', 'c9000000-0000-4000-8000-000000000002', 'accepted', 'c9000000-0000-4000-8000-000000000001');
INSERT INTO public.guardian_links (owner_id, guardian_id, status) VALUES
  ('c9000000-0000-4000-8000-000000000001', 'c9000000-0000-4000-8000-000000000002', 'accepted');

DO $$
DECLARE
  me CONSTANT UUID := 'c9000000-0000-4000-8000-000000000001';
  petro CONSTANT UUID := 'c9000000-0000-4000-8000-000000000002';
  t0 CONSTANT TIMESTAMPTZ := '2026-11-20 08:00+00';
  route CONSTANT JSONB := '[{"lat":50.4,"lng":28.6,"label":"Старт"}]';
  today CONSTANT DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  h UUID; back UUID; q BIGINT; n INT; a1 INT; a2 INT; i INT;
  gone BOOLEAN; r RECORD; area RECORD; region INT; lat FLOAT8; lng FLOAT8;
BEGIN
  -- 1. Скасували до того, як старт дійшов.
  IF public.cancel_hike_start(me, 'late', t0) IS NOT NULL THEN RAISE EXCEPTION 'Test 1 failed'; END IF;
  BEGIN
    PERFORM public.hike_start(me, 'late', route, t0, t0 + interval '4 hours', false, ARRAY[petro]);
    RAISE EXCEPTION 'Test 1b failed: cancelled start created a hike';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'start_cancelled' THEN RAISE; END IF;
  END;
  -- 2. Інший старт працює; скасування чужого client_id його не чіпає, свого — закриває (і вдруге — вже нічого).
  h := (public.hike_start(me, 'c1', route, t0, t0 + interval '4 hours', false, ARRAY[petro])).id;
  IF public.cancel_hike_start(me, 'other', t0) IS NOT NULL OR public.cancel_hike_start(petro, 'c1', t0) IS NOT NULL
     OR (SELECT status FROM public.hikes WHERE id = h) IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Test 2 failed'; END IF;
  back := public.cancel_hike_start(me, 'c1', t0);
  IF back IS DISTINCT FROM h OR (SELECT status FROM public.hikes WHERE id = h) IS DISTINCT FROM 'closed'
     OR public.cancel_hike_start(me, 'c1', t0) IS NOT NULL THEN RAISE EXCEPTION 'Test 2b failed'; END IF;

  -- 3. Черга: друга спроба забрала рядок — невдача першої його не звільняє.
  h := (public.hike_start(me, 'c2', route, t0, t0 + interval '4 hours', false, ARRAY[petro])).id;
  UPDATE public.hikes SET status = 'sos' WHERE id = h;
  SELECT t.id, t.attempt INTO q, a1 FROM public.guardian_outbox_take(t0, h) t WHERE t.channel = 'push';
  SELECT t.attempt INTO a2 FROM public.guardian_outbox_take(t0 + interval '1 minute', h) t WHERE t.id = q;
  IF (a1, a2) IS DISTINCT FROM (1, 2) THEN RAISE EXCEPTION 'Test 3 failed: %, %', a1, a2; END IF;
  PERFORM public.guardian_outbox_result(q, a1, false, t0 + interval '1 minute');
  IF EXISTS (SELECT 1 FROM public.guardian_outbox_take(t0 + interval '1 minute 1 second', h) t WHERE t.id = q) THEN RAISE EXCEPTION 'Test 3b failed: late failure freed the row'; END IF;
  -- …а «прийнято» від першої — правда, повторювати нема чого.
  PERFORM public.guardian_outbox_result(q, a1, true, t0 + interval '1 minute');
  IF (SELECT status FROM public.guardian_outbox WHERE id = q) IS DISTINCT FROM 'sent' THEN RAISE EXCEPTION 'Test 3c failed'; END IF;
  -- 4. Скасоване лишається скасованим.
  SELECT o.id INTO q FROM public.guardian_outbox o WHERE o.hike_id = h AND o.channel = 'telegram' AND o.kind = 'sos';
  UPDATE public.hikes SET status = 'active' WHERE id = h;
  PERFORM public.guardian_outbox_result(q, 2, true, t0 + interval '2 minutes');
  IF (SELECT status FROM public.guardian_outbox WHERE id = q) IS DISTINCT FROM 'cancelled' THEN RAISE EXCEPTION 'Test 4 failed'; END IF;

  -- 5. Ділянка й списання — одна дія.
  SELECT g.id, extensions.ST_Y(g.p), extensions.ST_X(g.p) INTO region, lat, lng
  FROM (SELECT x.id, extensions.ST_PointOnSurface(x.polygon::extensions.geometry) p FROM public.regions x ORDER BY x.id LIMIT 1) g;
  SELECT * INTO area FROM public.create_analysis_area_charged(me, 1, lat, lng, 5, region, 5);
  IF (area.slot::int, area.used, area.day) IS DISTINCT FROM (1, 1, today) THEN RAISE EXCEPTION 'Test 5 failed: %', area; END IF;
  SELECT count(*) INTO n FROM public.create_analysis_area_charged(me, 1, lat, lng, 5, region, 5);
  IF n <> 0 OR public.analysis_used_today(me, 1) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 5b failed: charged without an area'; END IF;
  -- 6. Поки перший розрахунок тривав, на ділянку списали ще раз — не прибираємо.
  SELECT * INTO r FROM public.charge_analysis(me, 1, 5);
  IF (r.used, r.day) IS DISTINCT FROM (2, today) THEN RAISE EXCEPTION 'Test 6 failed: %', r; END IF;
  gone := public.undo_new_analysis_area(me, area.id, 1, area.day, area.used);
  IF gone IS DISTINCT FROM false OR public.analysis_used_today(me, 1) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 6b failed'; END IF;
  -- 7. Ніхто не скористався — ділянки й списання немає.
  gone := public.undo_new_analysis_area(me, area.id, 1, area.day, area.used);
  IF gone IS DISTINCT FROM true OR public.analysis_used_today(me, 1) IS DISTINCT FROM 0
     OR EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) THEN RAISE EXCEPTION 'Test 7 failed'; END IF;
  -- 8. Ліміт вичерпано — ділянки теж немає.
  FOR i IN 1..5 LOOP PERFORM public.charge_analysis(me, 1, 5); END LOOP;
  SELECT count(*) INTO n FROM public.charge_analysis(me, 1, 5);
  IF n <> 0 THEN RAISE EXCEPTION 'Test 8 failed: over the limit'; END IF;
  BEGIN
    PERFORM public.create_analysis_area_charged(me, 1, lat, lng, 5, region, 5);
    RAISE EXCEPTION 'Test 8b failed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'analysis_limit_reached' THEN RAISE; END IF;
  END;
  IF EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) THEN RAISE EXCEPTION 'Test 8c failed: area without a charge'; END IF;
  -- 9. Повернення — саме тому дню.
  INSERT INTO public.analysis_usage (user_id, slot, day, count) VALUES (me, 1, today - 1, 3);
  PERFORM public.refund_analysis_on(me, 1, today - 1);
  IF (SELECT array_agg(u.count ORDER BY u.day) FROM public.analysis_usage u WHERE u.user_id = me) IS DISTINCT FROM ARRAY[2, 5] THEN RAISE EXCEPTION 'Test 9 failed'; END IF;

  -- 10. Бронь хвилі: одна; знята — можна знову.
  PERFORM public.refund_analysis_on(me, 1, today);
  SELECT * INTO area FROM public.create_analysis_area_charged(me, 1, lat, lng, 5, region, 5);
  IF public.claim_wave_alert(area.id, 'x', today) IS DISTINCT FROM true OR public.claim_wave_alert(area.id, 'x', today) IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 10 failed'; END IF;
  PERFORM public.release_wave_alert(area.id, 'x', today);
  IF public.claim_wave_alert(area.id, 'x', today) IS DISTINCT FROM true THEN RAISE EXCEPTION 'Test 10b failed'; END IF;

  -- 11. Видалення акаунта прибирає й позначки скасувань.
  PERFORM public.delete_user_account(me);
  IF EXISTS (SELECT 1 FROM public.hike_start_cancels WHERE owner_id = me) THEN RAISE EXCEPTION 'Test 11 failed'; END IF;
END $$;
RESET ROLE;

-- 12. Клієнт нічого з цього не бачить і не викликає.
DO $$
DECLARE fn TEXT; role_name TEXT;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF has_table_privilege(role_name, 'public.hike_start_cancels', 'SELECT, INSERT, UPDATE, DELETE') THEN RAISE EXCEPTION 'Test 12 failed: table, %', role_name; END IF;
    FOREACH fn IN ARRAY ARRAY[
      'public.cancel_hike_start(UUID, TEXT, TIMESTAMPTZ)', 'public.guardian_outbox_take(TIMESTAMPTZ, UUID, INT)',
      'public.guardian_outbox_result(BIGINT, INT, BOOLEAN, TIMESTAMPTZ)', 'public.charge_analysis(UUID, INT, INT)',
      'public.create_analysis_area_charged(UUID, INT, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT)',
      'public.refund_analysis_on(UUID, INT, DATE)', 'public.undo_new_analysis_area(UUID, UUID, INT, DATE, INT)',
      'public.release_wave_alert(UUID, TEXT, DATE)'
    ] LOOP
      IF has_function_privilege(role_name, fn, 'EXECUTE') THEN RAISE EXCEPTION 'Test 12b failed: %, %', fn, role_name; END IF;
    END LOOP;
  END LOOP;
  RAISE NOTICE '✅ cross_review_followup: all checks passed';
END $$;
ROLLBACK;
