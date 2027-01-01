-- ============================================================================
-- «Спори» — подарунок від кота (міграція 20261216120000)
--   гість — відмова; до часу подарунка — not_ready; після — +2..5 одразу, раз на добу за Києвом
--   (повтор і cron — нічого); вчорашній подарунок не заважає сьогоднішньому; вимикач — відмова;
--   час — детермінований у вікні; інші нагороди й далі нараховують r.amount; доступ лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('d3000001-0000-4000-8000-0000000000a1', 'cat@test.local', false, now() - INTERVAL '30 days'),
  ('d3000002-0000-4000-8000-0000000000a2', NULL, true, now() - INTERVAL '3 days'),
  ('d3000003-0000-4000-8000-0000000000a3', 'cat2@test.local', false, now() - INTERVAL '30 days'),
  ('d3000004-0000-4000-8000-0000000000a4', 'cat3@test.local', false, now() - INTERVAL '30 days');

CREATE FUNCTION pg_temp.spores(p_user UUID) RETURNS INT LANGUAGE sql AS $$
  SELECT spores FROM public.users WHERE id = p_user;
$$;

DO $$
DECLARE
  acc   CONSTANT UUID := 'd3000001-0000-4000-8000-0000000000a1';
  guest CONSTANT UUID := 'd3000002-0000-4000-8000-0000000000a2';
  acc2  CONSTANT UUID := 'd3000003-0000-4000-8000-0000000000a3';
  acc3  CONSTANT UUID := 'd3000004-0000-4000-8000-0000000000a4';
  v_day DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  res JSONB;
  v_amount INT;
  v_at TIMESTAMPTZ;
BEGIN
  -- 0. правило за замовчуванням — PO 2026-12-16: 2–5 спор, раз на добу, одразу;
  --    PO 2026-12-20: подарунок готовий від півночі за Києвом (перше пробудження за добу)
  IF NOT EXISTS (SELECT 1 FROM public.reward_rules WHERE kind = 'cat_gift' AND enabled AND amount = 5
                 AND daily_cap = 1 AND hold_minutes = 0
                 AND params = '{"min": 2, "max": 5, "from_minute": 0, "to_minute": 1}'::jsonb) THEN
    RAISE EXCEPTION 'Test 0 failed: default rule';
  END IF;

  -- 1. гість — відмова і в стані, і при спробі забрати
  res := public.cat_gift(guest, false);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'registration_required' THEN
    RAISE EXCEPTION 'Test 1 failed: %', res;
  END IF;
  res := public.cat_gift(guest, true);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'registration_required' OR pg_temp.spores(guest) IS DISTINCT FROM 0
     OR EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = guest) THEN
    RAISE EXCEPTION 'Test 1b failed: %', res;
  END IF;

  -- 2. час подарунка — детермінований і у вікні 08:00–21:00 за Києвом
  v_at := public.cat_gift_at(acc, v_day, '{"from_minute": 480, "to_minute": 1260}');
  IF v_at IS DISTINCT FROM public.cat_gift_at(acc, v_day, '{"from_minute": 480, "to_minute": 1260}')
     OR (v_at AT TIME ZONE 'Europe/Kyiv') < v_day + TIME '08:00'
     OR (v_at AT TIME ZONE 'Europe/Kyiv') >= v_day + TIME '21:00' THEN
    RAISE EXCEPTION 'Test 2 failed: %', v_at;
  END IF;

  -- 2b. правило за замовчуванням: подарунок готовий рівно з півночі за Києвом
  IF public.cat_gift_at(acc, v_day, (SELECT params FROM public.reward_rules WHERE kind = 'cat_gift'))
     <> (v_day::timestamp AT TIME ZONE 'Europe/Kyiv') THEN
    RAISE EXCEPTION 'Test 2b failed: gift is not ready from midnight';
  END IF;

  -- 3. стан: готовий, не забрано; забрати — +2..5 одразу, у журналі cat_gift / дата за Києвом
  res := public.cat_gift(acc, false);
  IF (res ->> 'ok')::boolean IS NOT TRUE OR (res ->> 'ready')::boolean IS NOT TRUE OR (res ->> 'claimed')::boolean IS DISTINCT FROM false
     OR (res ->> 'min')::int IS DISTINCT FROM 2 OR (res ->> 'max')::int IS DISTINCT FROM 5 THEN
    RAISE EXCEPTION 'Test 3 failed: %', res;
  END IF;
  res := public.cat_gift(acc, true);
  v_amount := (res ->> 'amount')::int;
  IF (res ->> 'awarded')::boolean IS NOT TRUE OR (res ->> 'claimed')::boolean IS NOT TRUE OR (res ->> 'ready')::boolean IS DISTINCT FROM false
     OR v_amount NOT BETWEEN 2 AND 5 OR (res ->> 'balance')::int IS DISTINCT FROM v_amount OR pg_temp.spores(acc) IS DISTINCT FROM v_amount THEN
    RAISE EXCEPTION 'Test 3b failed: %', res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.spores_ledger
                 WHERE user_id = acc AND reason = 'cat_gift' AND ref = v_day::text AND delta = v_amount) THEN
    RAISE EXCEPTION 'Test 3c failed: no ledger row';
  END IF;

  -- 4. повтор того ж дня і cron — нічого більше
  res := public.cat_gift(acc, true);
  IF (res ->> 'awarded')::boolean IS DISTINCT FROM false OR (res ->> 'claimed')::boolean IS NOT TRUE OR (res ->> 'ready')::boolean IS DISTINCT FROM false
     OR (res ->> 'amount')::int IS DISTINCT FROM v_amount OR pg_temp.spores(acc) IS DISTINCT FROM v_amount THEN
    RAISE EXCEPTION 'Test 4 failed: %', res;
  END IF;
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(acc) IS DISTINCT FROM v_amount
     OR (SELECT count(*) FROM public.reward_claims WHERE user_id = acc AND kind = 'cat_gift') IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Test 4b failed: %', pg_temp.spores(acc);
  END IF;

  -- 5. вчорашній подарунок не заважає сьогоднішньому
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, step, amount, decided_at)
  VALUES (acc2, 'cat_gift', (v_day - 1)::text, now() - INTERVAL '1 day', 'awarded', 'award', 3, now() - INTERVAL '1 day');
  res := public.cat_gift(acc2, true);
  IF (res ->> 'awarded')::boolean IS NOT TRUE OR (res ->> 'amount')::int NOT BETWEEN 2 AND 5 THEN
    RAISE EXCEPTION 'Test 5 failed: %', res;
  END IF;

  -- 6. до часу подарунка — not_ready, нічого не створено (вікно — остання хвилина доби)
  UPDATE public.reward_rules SET params = params || '{"from_minute": 1439, "to_minute": 1440}' WHERE kind = 'cat_gift';
  IF (now() AT TIME ZONE 'Europe/Kyiv')::time < TIME '23:59' THEN
    res := public.cat_gift(acc3, false);
    IF (res ->> 'ok')::boolean IS NOT TRUE OR (res ->> 'ready')::boolean IS DISTINCT FROM false OR (res ->> 'claimed')::boolean IS DISTINCT FROM false
       OR (res ->> 'available_at')::timestamptz <= now() THEN
      RAISE EXCEPTION 'Test 6 failed: %', res;
    END IF;
    res := public.cat_gift(acc3, true);
    IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'not_ready' OR pg_temp.spores(acc3) IS DISTINCT FROM 0
       OR EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = acc3) THEN
      RAISE EXCEPTION 'Test 6b failed: %', res;
    END IF;
  END IF;

  -- 7. вимикач: відмова, стан — недоступно
  UPDATE public.reward_rules SET enabled = false, params = params || '{"from_minute": 0, "to_minute": 1}' WHERE kind = 'cat_gift';
  res := public.cat_gift(acc3, true);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'reward_disabled' OR pg_temp.spores(acc3) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 7 failed: %', res;
  END IF;
  IF (public.cat_gift(acc3, false) ->> 'available')::boolean THEN RAISE EXCEPTION 'Test 7b failed'; END IF;

  -- 8. інші нагороди й далі нараховують суму з правила (заявка без amount)
  UPDATE public.users SET knowledge_certified_at = now() WHERE id = acc3;
  res := public.certificate_reward(acc3, true);
  IF (res ->> 'awarded')::boolean IS NOT TRUE OR pg_temp.spores(acc3) IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION 'Test 8 failed: %', res;
  END IF;

  -- 9. клієнт викликати не може
  IF has_function_privilege('authenticated', 'public.cat_gift(uuid, boolean)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.cat_gift(uuid, boolean)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('service_role', 'public.cat_gift(uuid, boolean)', 'EXECUTE') IS NOT TRUE
     OR has_function_privilege('authenticated', 'public.cat_gift_at(uuid, date, jsonb)', 'EXECUTE') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 9 failed: wrong grants';
  END IF;

  RAISE NOTICE 'cat_gift: all tests passed';
END;
$$;

ROLLBACK;
