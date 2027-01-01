-- ============================================================================
-- Черга тривог Наглядача (міграція 20261225230000)
--   * зміна стану походу сама ставить тривогу в чергу; невдача лишає її в черзі;
--   * прийняте не надсилається вдруге; причина зникла — надсилання припинено;
--   * зник останній Наглядач — сповіщення власнику;
--   * старт походу — разом із Наглядачами або ніяк;
--   * клієнт черги не бачить і функцій не викликає.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email) VALUES
  ('c7000000-0000-4000-8000-000000000001', 'ob-owner@test.local'),
  ('c7000000-0000-4000-8000-000000000002', 'ob-guard@test.local'),
  ('c7000000-0000-4000-8000-000000000003', 'ob-guard2@test.local');

SET LOCAL ROLE service_role;
INSERT INTO public.friendships (user_a, user_b, status, requested_by) VALUES
  ('c7000000-0000-4000-8000-000000000001', 'c7000000-0000-4000-8000-000000000002', 'accepted', 'c7000000-0000-4000-8000-000000000001'),
  ('c7000000-0000-4000-8000-000000000001', 'c7000000-0000-4000-8000-000000000003', 'accepted', 'c7000000-0000-4000-8000-000000000001');
INSERT INTO public.guardian_links (owner_id, guardian_id, status) VALUES
  ('c7000000-0000-4000-8000-000000000001', 'c7000000-0000-4000-8000-000000000002', 'accepted'),
  ('c7000000-0000-4000-8000-000000000001', 'c7000000-0000-4000-8000-000000000003', 'pending');

DO $$
DECLARE
  me CONSTANT UUID := 'c7000000-0000-4000-8000-000000000001';
  petro CONSTANT UUID := 'c7000000-0000-4000-8000-000000000002';
  t0 CONSTANT TIMESTAMPTZ := '2026-11-20 08:00+00';
  route CONSTANT JSONB := '[{"lat":50.4,"lng":28.6,"label":"Старт"}]';
  h UUID;
  n INT;
  i INT;
  r RECORD;
BEGIN
  -- 1. Один із Наглядачів не погодився — походу немає зовсім.
  BEGIN
    PERFORM public.hike_start(me, 'c1', route, t0, t0 + interval '4 hours', false, ARRAY[petro, 'c7000000-0000-4000-8000-000000000003'::uuid]);
    RAISE EXCEPTION 'Test 1 failed: started without consent';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'guardian_not_accepted' THEN RAISE; END IF;
  END;
  IF EXISTS (SELECT 1 FROM public.hikes WHERE owner_id = me) THEN RAISE EXCEPTION 'Test 1b failed: hike left behind'; END IF;

  h := (public.hike_start(me, 'c1', route, t0, t0 + interval '4 hours', true, ARRAY[petro])).id;
  IF (SELECT count(*) FROM public.hike_guardians WHERE hike_id = h) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 1c failed'; END IF;
  IF EXISTS (SELECT 1 FROM public.guardian_outbox WHERE hike_id = h) THEN RAISE EXCEPTION 'Test 1d failed: start is not an alarm'; END IF;

  -- 2. Тривога за розкладом: у черзі обидва канали; невдача → повтор наступної хвилини.
  PERFORM public.hike_tick(t0 + interval '4 hours');
  -- 2a. «Все добре?» — власнику, лише push; невдача → повтор; настала тривога → старе питання скасовано.
  SELECT string_agg(c.kind || ':' || c.channel || ':' || (c.recipient_id = me)::text, ',') INTO r FROM public.guardian_outbox_claim(t0 + interval '4 hours') c;
  IF r.string_agg IS DISTINCT FROM 'check:push:true' THEN RAISE EXCEPTION 'Test 2a failed: %', r.string_agg; END IF;
  PERFORM public.guardian_outbox_done(o.id, false, t0 + interval '4 hours') FROM public.guardian_outbox o WHERE o.hike_id = h;
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '4 hours 1 minute');
  IF n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 2a2 failed: % rows on retry', n; END IF;
  PERFORM public.hike_tick(t0 + interval '4 hours 15 minutes');
  IF (SELECT status FROM public.guardian_outbox WHERE hike_id = h AND kind = 'check') IS DISTINCT FROM 'cancelled' THEN RAISE EXCEPTION 'Test 2a3 failed'; END IF;
  SELECT string_agg(o.channel, ',') INTO r FROM public.guardian_outbox o WHERE o.hike_id = h AND o.kind = 'alert_owner' AND o.recipient_id = me AND o.status = 'pending';
  IF r.string_agg IS DISTINCT FROM 'push' THEN RAISE EXCEPTION 'Test 2a4 failed: %', r.string_agg; END IF;
  -- Далі — лише рядки Наглядачів.
  UPDATE public.guardian_outbox SET status = 'sent' WHERE hike_id = h AND kind = 'alert_owner';
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '4 hours 15 minutes');
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 2 failed: % rows', n; END IF;
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '4 hours 15 minutes 5 seconds');
  IF n IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 2b failed: leased rows claimed twice'; END IF;
  PERFORM public.guardian_outbox_done(o.id, false, t0 + interval '4 hours 15 minutes') FROM public.guardian_outbox o WHERE o.hike_id = h;
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '4 hours 16 minutes');
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 2c failed: % rows on retry', n; END IF;
  -- Процес помер, результату немає — рядок звільняється сам.
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '4 hours 17 minutes');
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 2d failed: % rows after a lost worker', n; END IF;

  -- 3. Прийняте сервісом удруге не надсилається.
  PERFORM public.guardian_outbox_done(o.id, o.channel = 'push', t0 + interval '4 hours 17 minutes') FROM public.guardian_outbox o WHERE o.hike_id = h;
  SELECT string_agg(c.channel, ',') INTO r FROM public.guardian_outbox_claim(t0 + interval '4 hours 18 minutes') c;
  IF r.string_agg IS DISTINCT FROM 'telegram' THEN RAISE EXCEPTION 'Test 3 failed: %', r.string_agg; END IF;

  -- 4. Після 10 спроб — раз на 5 хв; повтор людини паузи не чекає.
  FOR i IN 1..12 LOOP
    PERFORM public.guardian_outbox_claim(t0 + interval '5 hours' + i * interval '10 minutes');
    PERFORM public.guardian_outbox_done(o.id, false, t0 + interval '5 hours' + i * interval '10 minutes')
    FROM public.guardian_outbox o WHERE o.hike_id = h AND o.status = 'pending';
  END LOOP;
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '7 hours 1 minute');
  IF n IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 4 failed: no pause after many attempts'; END IF;
  SELECT count(*) INTO n FROM public.guardian_outbox_claim(t0 + interval '7 hours 1 minute', h);
  IF n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 4b failed: manual retry waits'; END IF;

  -- 5. «Все добре» — недоставлену тривогу скасовано; SOS — нова; новий цикл SOS — теж нова.
  UPDATE public.hikes SET status = 'active' WHERE id = h;
  IF EXISTS (SELECT 1 FROM public.guardian_outbox WHERE hike_id = h AND status = 'pending') THEN RAISE EXCEPTION 'Test 5 failed: stale alert'; END IF;
  UPDATE public.hikes SET status = 'sos' WHERE id = h;
  UPDATE public.hikes SET battery = 50 WHERE id = h; -- інші зміни черги не чіпають
  SELECT count(*) INTO n FROM public.guardian_outbox WHERE hike_id = h AND kind = 'sos' AND status = 'pending';
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 5b failed: %', n; END IF;
  UPDATE public.hikes SET status = 'active', sos_revision = 1 WHERE id = h;
  UPDATE public.hikes SET status = 'sos' WHERE id = h;
  SELECT count(*) INTO n FROM public.guardian_outbox WHERE hike_id = h AND kind = 'sos' AND status = 'pending' AND sos_revision = 1;
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 5c failed: %', n; END IF;

  -- 6. Наглядач зник під час походу → його рядки скасовано, власнику — сповіщення.
  DELETE FROM public.guardian_links WHERE owner_id = me AND guardian_id = petro;
  IF EXISTS (SELECT 1 FROM public.guardian_outbox WHERE hike_id = h AND recipient_id = petro AND status = 'pending') THEN
    RAISE EXCEPTION 'Test 6 failed: former guardian still notified';
  END IF;
  SELECT count(*) INTO n FROM public.guardian_outbox WHERE hike_id = h AND recipient_id = me AND kind = 'guardian_left' AND status = 'pending';
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 6b failed: owner not told (%)', n; END IF;

  -- 7. Похід завершено — черга порожня.
  UPDATE public.hikes SET status = 'closed', closed_at = t0 + interval '8 hours', closed_reason = 'home' WHERE id = h;
  IF EXISTS (SELECT 1 FROM public.guardian_outbox WHERE hike_id = h) THEN RAISE EXCEPTION 'Test 7 failed: queue kept after close'; END IF;

  -- 8. Видалення акаунтів: Наглядача — власник дізнається; власника — каскад без помилок.
  INSERT INTO public.guardian_links (owner_id, guardian_id, status) VALUES (me, petro, 'accepted');
  h := (public.hike_start(me, 'c2', route, t0, t0 + interval '4 hours', false, ARRAY[petro])).id;
  PERFORM public.delete_user_account(petro);
  SELECT count(*) INTO n FROM public.guardian_outbox WHERE hike_id = h AND kind = 'guardian_left' AND recipient_id = me;
  IF n IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 8 failed: %', n; END IF;
  PERFORM public.delete_user_account(me);
  IF EXISTS (SELECT 1 FROM public.guardian_outbox WHERE hike_id = h) THEN RAISE EXCEPTION 'Test 8b failed'; END IF;
END $$;
RESET ROLE;

-- 9. Клієнт: ні читати, ні викликати.
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM 1 FROM public.guardian_outbox;
    RAISE EXCEPTION 'Test 9 failed: client reads the queue';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.guardian_outbox_claim(now());
    RAISE EXCEPTION 'Test 9b failed: client claims the queue';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE '✅ guardian_outbox: all checks passed';
END $$;

ROLLBACK;
