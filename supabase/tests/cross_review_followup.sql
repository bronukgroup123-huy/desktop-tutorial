-- ============================================================================
-- Друга й третя звірки (міграція 20261231160000)
--   * скасований старт не створює походу, навіть якщо запит дійшов пізніше; наявний похід закривається;
--   * запізніла невдача старої спроби не звільняє рядок нової, «прийнято» зараховується, скасоване — ні;
--   * попередня версія сервера: скасоване лишається скасованим, її невдача чужу оренду не звільняє;
--   * аналіз — операція: списання й повернення рівно один раз, саме за той день; зайняту ділянку не прибираємо;
--   * бронь хвилі: чужу не зняти, після збою процесу — ще раз, до трьох спроб; усе — лише service_role.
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
  p public.hikes;
  -- день, коли спливла бронь (оренду в тесті відсуваємо на секунду назад)
  leased_day DATE := ((now() - interval '1 second') AT TIME ZONE 'Europe/Kyiv')::date;
  today CONSTANT DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  h UUID; back UUID; q BIGINT; n INT; a1 INT; a2 INT; i INT;
  r RECORD; area RECORD; region INT; lat FLOAT8; lng FLOAT8; l1 UUID; l2 UUID;
  op1 CONSTANT UUID := gen_random_uuid(); op2 CONSTANT UUID := gen_random_uuid(); op3 CONSTANT UUID := gen_random_uuid(); op4 CONSTANT UUID := gen_random_uuid();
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

  -- 4б. Те саме з викликом попередньої версії сервера; її невдача чинну оренду не звільняє.
  PERFORM public.guardian_outbox_done(q, true, t0 + interval '2 minutes');
  IF (SELECT status FROM public.guardian_outbox WHERE id = q) IS DISTINCT FROM 'cancelled' THEN RAISE EXCEPTION 'Test 4b failed'; END IF;
  UPDATE public.hikes SET status = 'sos', sos_revision = sos_revision + 1 WHERE id = h;
  SELECT t.id INTO q FROM public.guardian_outbox_take(t0 + interval '3 minutes', h) t WHERE t.channel = 'push';
  PERFORM public.guardian_outbox_done(q, false, t0 + interval '3 minutes 5 seconds');
  IF EXISTS (SELECT 1 FROM public.guardian_outbox_take(t0 + interval '3 minutes 10 seconds', h) t WHERE t.id = q) THEN RAISE EXCEPTION 'Test 4c failed: old failure freed the lease'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.guardian_outbox_take(t0 + interval '4 minutes', h) t WHERE t.id = q) THEN RAISE EXCEPTION 'Test 4d failed: alarm lost'; END IF;
  -- …і не відсуває часу наступної спроби, який належить новішій: оренда мине — рядок одразу вільний і для розкладу.
  PERFORM public.guardian_outbox_done(q, false, t0 + interval '4 minutes 45 seconds');
  IF NOT EXISTS (SELECT 1 FROM public.guardian_outbox_take(t0 + interval '4 minutes 51 seconds') t WHERE t.id = q) THEN RAISE EXCEPTION 'Test 4f failed: old failure delayed the retry'; END IF;
  PERFORM public.guardian_outbox_done(q, true, t0 + interval '5 minutes');
  IF (SELECT status FROM public.guardian_outbox WHERE id = q) IS DISTINCT FROM 'sent' THEN RAISE EXCEPTION 'Test 4e failed'; END IF;

  -- 4в. Місце в поході: рухається лише вперед за часом виміру, хоч у якому порядку дійшли пакети.
  SELECT * INTO p FROM public.hike_track_apply(h, 2, 50.2, 28.2, 5, t0 + interval '2 minutes', 7, 80, false, t0 + interval '2 minutes');
  IF (p.last_lat, p.track_seq, p.clock_offset_s, p.battery::int) IS DISTINCT FROM (50.2::float8, 2::bigint, 7, 80) THEN RAISE EXCEPTION 'Test 4g failed: %', p; END IF;
  -- новіший номер зі старішим місцем: номер і батарея нові, місце — ні
  SELECT * INTO p FROM public.hike_track_apply(h, 3, 50.1, 28.1, 5, t0 + interval '1 minute', 9, 79, true, t0 + interval '3 minutes');
  IF (p.last_lat, p.last_at, p.track_seq, p.clock_offset_s, p.battery::int, p.gps_issue_at) IS DISTINCT FROM (50.2::float8, t0 + interval '2 minutes', 3::bigint, 9, 79, t0 + interval '3 minutes') THEN RAISE EXCEPTION 'Test 4h failed: %', p; END IF;
  -- запізнілий номер із новішим місцем: місце нове, решта — як була; «на зв'язку» назад не йде
  SELECT * INTO p FROM public.hike_track_apply(h, 1, 50.3, 28.3, 5, t0 + interval '2 minutes 30 seconds', 0, 99, true, t0 + interval '2 minutes 50 seconds');
  IF (p.last_lat, p.track_seq, p.clock_offset_s, p.battery::int, p.last_signal_at) IS DISTINCT FROM (50.3::float8, 3::bigint, 9, 79, t0 + interval '3 minutes') THEN RAISE EXCEPTION 'Test 4i failed: %', p; END IF;
  -- стара версія без номера; пакет без місця
  SELECT * INTO p FROM public.hike_track_apply(h, NULL, 50.1, 28.1, 5, t0, 0, 50, false, t0 + interval '4 minutes');
  IF (p.last_lat, p.track_seq, p.clock_offset_s, p.battery::int) IS DISTINCT FROM (50.3::float8, 3::bigint, 9, 79) THEN RAISE EXCEPTION 'Test 4j failed: %', p; END IF;
  SELECT * INTO p FROM public.hike_track_apply(h, 4, NULL, NULL, NULL, NULL, NULL, NULL, false, t0 + interval '5 minutes');
  IF (p.last_lat, p.track_seq, p.clock_offset_s, p.battery::int, p.last_signal_at) IS DISTINCT FROM (50.3::float8, 4::bigint, 9, 79, t0 + interval '5 minutes') THEN RAISE EXCEPTION 'Test 4k failed: %', p; END IF;
  UPDATE public.hikes SET status = 'closed', closed_at = t0 + interval '6 minutes', closed_reason = 'home' WHERE id = h;
  IF EXISTS (SELECT 1 FROM public.hike_track_apply(h, 5, 50.4, 28.4, 5, t0 + interval '6 minutes', 0, 1, false, t0 + interval '6 minutes')) THEN RAISE EXCEPTION 'Test 4l failed: closed hike moved'; END IF;

  -- 5. Нова ділянка, списання й операція — одна дія; повтор того самого запиту нічого не додає.
  SELECT g.id, extensions.ST_Y(g.p), extensions.ST_X(g.p) INTO region, lat, lng
  FROM (SELECT x.id, extensions.ST_PointOnSurface(x.polygon::extensions.geometry) p FROM public.regions x ORDER BY x.id LIMIT 1) g;
  SELECT * INTO area FROM public.analysis_begin_new(op1, me, 1, lat, lng, 5, region, 5);
  IF (area.slot::int, area.used, area.day) IS DISTINCT FROM (1, 1, today) THEN RAISE EXCEPTION 'Test 5 failed: %', area; END IF;
  SELECT * INTO r FROM public.analysis_begin_new(op1, me, 1, lat, lng, 5, region, 5);
  IF r IS DISTINCT FROM area OR public.analysis_used_today(me, 1) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 5b failed: repeat charged again'; END IF;
  SELECT count(*) INTO n FROM public.analysis_begin_new(op2, me, 1, lat, lng, 5, region, 5);
  IF n IS DISTINCT FROM 0 OR public.analysis_used_today(me, 1) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 5c failed: charged without an area'; END IF;
  -- 6. Перший розрахунок почався вчора, другий (безкоштовний) триває: повернення — вчорашнє, ділянка лишається.
  UPDATE public.analysis_operations SET day = today - 1 WHERE id = op1;
  UPDATE public.analysis_usage SET day = today - 1 WHERE user_id = me;
  SELECT * INTO r FROM public.analysis_begin(op2, me, area.id, 1, NULL);
  IF r.used IS NOT NULL OR public.analysis_used_today(me, 1) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 6 failed: free refresh charged'; END IF;
  SELECT * INTO r FROM public.analysis_begin(op3, me, area.id, 1, 5);
  IF (r.used, r.day) IS DISTINCT FROM (1, today) THEN RAISE EXCEPTION 'Test 6b failed: %', r; END IF;
  IF public.analysis_cancel(op1, me) IS DISTINCT FROM 'refunded' OR public.analysis_cancel(op1, me) IS DISTINCT FROM 'refunded' THEN RAISE EXCEPTION 'Test 6c failed'; END IF;
  IF (SELECT array_agg(u.count ORDER BY u.day) FROM public.analysis_usage u WHERE u.user_id = me) IS DISTINCT FROM ARRAY[0, 1]
     OR NOT EXISTS (SELECT 1 FROM public.analysis_areas WHERE id = area.id) THEN RAISE EXCEPTION 'Test 6d failed'; END IF;
  -- 7. Остання невдача прибирає порожню ділянку; списання повернуто раз, навіть коли скасували двічі.
  PERFORM public.analysis_cancel(op3, me);
  IF NOT EXISTS (SELECT 1 FROM public.analysis_areas WHERE id = area.id) THEN RAISE EXCEPTION 'Test 7 failed: area in use removed'; END IF;
  PERFORM public.analysis_cancel(op2, me);
  PERFORM public.analysis_cancel(op3, me);
  IF EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) OR public.analysis_used_today(me, 1) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 7b failed'; END IF;
  -- 8. Скасовано раніше, ніж дійшло списання, — нічого не списується й ділянки немає.
  PERFORM public.analysis_cancel(op4, me);
  BEGIN
    PERFORM public.analysis_begin_new(op4, me, 1, lat, lng, 5, region, 5);
    RAISE EXCEPTION 'Test 8 failed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'operation_closed' THEN RAISE; END IF;
  END;
  IF EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) OR public.analysis_used_today(me, 1) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 8b failed'; END IF;
  -- 9. Ліміт вичерпано — ділянки теж немає; обірваний розрахунок повертається перед наступним.
  area.id := (SELECT b.id FROM public.analysis_begin_new(gen_random_uuid(), me, 1, lat, lng, 5, region, 5) b);
  FOR i IN 1..4 LOOP PERFORM public.analysis_begin(gen_random_uuid(), me, area.id, 1, 5); END LOOP;
  SELECT count(*) INTO n FROM public.analysis_begin(gen_random_uuid(), me, area.id, 1, 5);
  IF n IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 9 failed: over the limit'; END IF;
  PERFORM public.delete_analysis_area(me, area.id);
  BEGIN
    PERFORM public.analysis_begin_new(gen_random_uuid(), me, 1, lat, lng, 5, region, 5);
    RAISE EXCEPTION 'Test 9b failed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'analysis_limit_reached' THEN RAISE; END IF;
  END;
  IF EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) THEN RAISE EXCEPTION 'Test 9c failed: area without a charge'; END IF;
  UPDATE public.analysis_operations SET created_at = now() - interval '16 minutes' WHERE user_id = me AND state = 'reserved';
  a1 := (SELECT used FROM public.analysis_begin_new(gen_random_uuid(), me, 1, lat, lng, 5, region, 5));
  IF a1 IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 9d failed: %', a1; END IF;
  -- 9б. Обірвана нова ділянка місця не займає: інша точка створюється, хоч ліміт — одна. А почати аналіз самої обірваної
  -- не можна — її прибирає той самий виклик; чужої, видаленої чи з іншим номером — теж. Списань від відмов немає.
  UPDATE public.analysis_operations SET created_at = now() - interval '16 minutes' WHERE user_id = me AND state = 'reserved';
  SELECT * INTO r FROM public.analysis_begin_new(gen_random_uuid(), me, 1, lat, lng, 5, region, 5);
  IF r.id IS NULL OR r.used IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 9e failed: %', r; END IF;
  FOR i IN 1..3 LOOP
    IF i = 3 THEN UPDATE public.analysis_operations SET created_at = now() - interval '16 minutes' WHERE user_id = me AND state = 'reserved'; END IF;
    BEGIN
      PERFORM public.analysis_begin(gen_random_uuid(), CASE i WHEN 1 THEN petro ELSE me END, r.id, CASE i WHEN 2 THEN 2 ELSE 1 END, 5);
      RAISE EXCEPTION 'Test 9f failed: %', i;
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM IS DISTINCT FROM 'area_not_found' THEN RAISE; END IF;
    END;
    IF EXISTS (SELECT 1 FROM public.analysis_operations WHERE area_id = r.id AND NOT new_area) THEN RAISE EXCEPTION 'Test 9g failed'; END IF;
  END LOOP;
  -- відмова скасувала й прибирання — його зробить наступний успішний виклик
  PERFORM public.analysis_sweep(me);
  IF EXISTS (SELECT 1 FROM public.analysis_areas WHERE user_id = me) OR public.analysis_used_today(me, 1) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 9h failed'; END IF;
  PERFORM public.analysis_begin_new(gen_random_uuid(), me, 1, lat, lng, 5, region, 5);
  -- 10. Збережено — повертати нічого, навіть якщо відповідь про збереження загубилась; чужу операцію не чіпаємо.
  SELECT o.id, o.area_id INTO r FROM public.analysis_operations o WHERE o.user_id = me AND o.state = 'reserved';
  IF public.analysis_cancel(r.id, petro) IS DISTINCT FROM 'refunded' OR (SELECT state FROM public.analysis_operations WHERE id = r.id) IS DISTINCT FROM 'reserved' THEN RAISE EXCEPTION 'Test 10 failed: foreign operation'; END IF;
  PERFORM public.analysis_finish(r.id, me, '{"ok":1}'::jsonb);
  PERFORM public.analysis_finish(r.id, me, '{"ok":2}'::jsonb);
  IF public.analysis_cancel(r.id, me) IS DISTINCT FROM 'done' OR public.analysis_used_today(me, 1) IS DISTINCT FROM 1
     OR (SELECT last_result FROM public.analysis_areas WHERE id = r.area_id) IS DISTINCT FROM '{"ok":1}'::jsonb THEN RAISE EXCEPTION 'Test 10b failed'; END IF;

  -- 10в. Бронь хвилі: одна; невдача знімає лише свою; процес упав — до трьох спроб; прийнято — більше ніколи.
  l1 := (SELECT lease FROM public.wave_alert_begin(r.area_id, 'x', today));
  IF l1 IS NULL OR (SELECT (b.lease IS NULL, b.outcome) FROM public.wave_alert_begin(r.area_id, 'x', today) b) IS DISTINCT FROM (true, 'busy'::text) THEN RAISE EXCEPTION 'Test 10c failed'; END IF;
  PERFORM public.wave_alert_end(r.area_id, 'x', today, l1, false);
  l1 := (SELECT lease FROM public.wave_alert_begin(r.area_id, 'x', today));
  UPDATE public.wave_alerts SET leased_until = now() - interval '1 second' WHERE area_id = r.area_id;
  SELECT b.lease, b.attempt INTO l2, n FROM public.wave_alert_begin(r.area_id, 'x', today) b;
  IF l1 IS NULL OR l2 IS NULL OR l2 = l1 OR n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 10d failed'; END IF;
  IF public.wave_alert_end(r.area_id, 'x', today, l1, false) IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 10e failed: late failure removed a live lease'; END IF;
  FOR i IN 1..3 LOOP
    UPDATE public.wave_alerts SET leased_until = now() - interval '1 second' WHERE area_id = r.area_id;
    PERFORM public.wave_alert_begin(r.area_id, 'x', today);
  END LOOP;
  IF (SELECT attempts FROM public.wave_alerts WHERE area_id = r.area_id) IS DISTINCT FROM 3::smallint THEN RAISE EXCEPTION 'Test 10f failed'; END IF;
  -- три обірвані спроби — «невідомо», а не «надіслано»: це видно в підсумку дня
  UPDATE public.wave_alerts SET leased_until = now() - interval '1 second' WHERE area_id = r.area_id;
  IF (SELECT (b.lease IS NULL, b.outcome) FROM public.wave_alert_begin(r.area_id, 'x', today) b) IS DISTINCT FROM (true, 'exhausted'::text)
     OR (public.wave_alert_remaining(leased_day)->>'unconfirmed')::int IS DISTINCT FROM 1
     OR (public.wave_alert_remaining(leased_day - 1)->>'unconfirmed')::int IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 10h failed'; END IF;
  PERFORM public.wave_alert_end(r.area_id, 'x', today, l1, true);
  UPDATE public.wave_alerts SET attempts = 1 WHERE area_id = r.area_id;
  IF (SELECT (b.lease IS NULL, b.outcome) FROM public.wave_alert_begin(r.area_id, 'x', today) b) IS DISTINCT FROM (true, 'accepted'::text)
     OR (public.wave_alert_remaining(leased_day)->>'unconfirmed')::int IS DISTINCT FROM 0 OR public.claim_wave_alert(r.area_id, 'x', today) IS DISTINCT FROM false
     OR public.wave_alert_sent(r.area_id, 'x', today) IS DISTINCT FROM true THEN RAISE EXCEPTION 'Test 10g failed: accepted wave sent again'; END IF;

  -- 11. Видалення акаунта прибирає й позначки скасувань.
  PERFORM public.delete_user_account(me);
  IF EXISTS (SELECT 1 FROM public.hike_start_cancels WHERE owner_id = me) OR EXISTS (SELECT 1 FROM public.analysis_operations WHERE user_id = me) THEN RAISE EXCEPTION 'Test 11 failed'; END IF;
END $$;
RESET ROLE;

-- 12. Клієнт нічого з цього не бачить і не викликає.
DO $$
DECLARE fn TEXT; role_name TEXT;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF has_table_privilege(role_name, 'public.hike_start_cancels', 'SELECT, INSERT, UPDATE, DELETE') IS DISTINCT FROM FALSE
       OR has_table_privilege(role_name, 'public.analysis_operations', 'SELECT, INSERT, UPDATE, DELETE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 12 failed: table, %', role_name; END IF;
    FOREACH fn IN ARRAY ARRAY[
      'public.cancel_hike_start(UUID, TEXT, TIMESTAMPTZ)', 'public.guardian_outbox_take(TIMESTAMPTZ, UUID, INT)',
      'public.guardian_outbox_result(BIGINT, INT, BOOLEAN, TIMESTAMPTZ)', 'public.analysis_lock(UUID)',
      'public.analysis_cancel(UUID, UUID)', 'public.analysis_sweep(UUID)', 'public.analysis_begin(UUID, UUID, UUID, INT, INT)',
      'public.analysis_begin_new(UUID, UUID, INT, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT)',
      'public.analysis_finish(UUID, UUID, JSONB)', 'public.wave_alert_begin(UUID, TEXT, DATE)',
      'public.wave_alert_end(UUID, TEXT, DATE, UUID, BOOLEAN)', 'public.guardian_outbox_done(BIGINT, BOOLEAN, TIMESTAMPTZ)',
      'public.wave_alert_defer(UUID, DATE, SMALLINT)', 'public.wave_alert_remaining(DATE)', 'public.wave_alert_lease(DATE, INTEGER)',
      'public.hike_track_apply(UUID, BIGINT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, INT, INT, BOOLEAN, TIMESTAMPTZ)'
    ] LOOP
      IF has_function_privilege(role_name, fn, 'EXECUTE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 12b failed: %, %', fn, role_name; END IF;
    END LOOP;
  END LOOP;
  RAISE NOTICE '✅ cross_review_followup: all checks passed';
END $$;
ROLLBACK;
