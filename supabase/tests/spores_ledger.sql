-- ============================================================================
-- B9.6a: «спори» — журнал і нарахування (міграція 20261202120000; ADR-021 §21.6.1)
--   * безпечний похід +15 (лише «Я вдома», без тривоги/SOS, ≥ 30 хв), 1/добу;
--   * чек-лист +3, 1/добу; новий трофей +5, 2/добу; запрошення +50 обом разом із +10 рейтингу;
--   * повтор тієї самої події нічого не дає; гостям — нічого; users.spores = сума журналу;
--   * клієнт не бачить журналу й не викликає функцій.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('5a000001-0000-4000-8000-0000000005a1', 'walker@test.local', false, now()),
  ('5a000002-0000-4000-8000-0000000005a2', NULL, true, now()),
  ('5a000003-0000-4000-8000-0000000005a3', 'friend@test.local', false, now());

SET LOCAL ROLE service_role;

DO $$
DECLARE
  walker CONSTANT UUID := '5a000001-0000-4000-8000-0000000005a1';
  guest  CONSTANT UUID := '5a000002-0000-4000-8000-0000000005a2';
  friend CONSTANT UUID := '5a000003-0000-4000-8000-0000000005a3';
  h1 UUID; h2 UUID; h3 UUID; h4 UUID;
  r JSONB;
BEGIN
  -- 1. похід із чек-листом: +3; «Я вдома» після 2 год → +15
  INSERT INTO public.hikes (owner_id, route, expected_return, started_at, checklist_done)
  VALUES (walker, '[{"lat":50,"lng":24}]', now() + INTERVAL '3 hours', now() - INTERVAL '2 hours', true) RETURNING id INTO h1;
  IF (SELECT spores FROM public.users WHERE id = walker) <> 3 THEN
    RAISE EXCEPTION 'Test 1a failed: checklist %', (SELECT spores FROM public.users WHERE id = walker);
  END IF;
  UPDATE public.hikes SET status = 'closed', closed_at = now(), closed_reason = 'home' WHERE id = h1;
  IF (SELECT spores FROM public.users WHERE id = walker) <> 18 THEN
    RAISE EXCEPTION 'Test 1b failed: safe hike %', (SELECT spores FROM public.users WHERE id = walker);
  END IF;

  -- 2. другий похід за добу: ні чек-листа, ні безпечного походу (ліміт 1/добу)
  INSERT INTO public.hikes (owner_id, route, expected_return, started_at, checklist_done)
  VALUES (walker, '[{"lat":50,"lng":24}]', now() + INTERVAL '3 hours', now() - INTERVAL '3 hours', true) RETURNING id INTO h2;
  UPDATE public.hikes SET status = 'closed', closed_at = now(), closed_reason = 'home' WHERE id = h2;
  IF (SELECT spores FROM public.users WHERE id = walker) <> 18 THEN
    RAISE EXCEPTION 'Test 2 failed: daily caps %', (SELECT spores FROM public.users WHERE id = walker);
  END IF;

  -- 3. не безпечні: коротший за 30 хв; із тривогою; закритий не «Я вдома»
  INSERT INTO public.hikes (owner_id, route, expected_return, started_at)
  VALUES (friend, '[{"lat":50,"lng":24}]', now() + INTERVAL '3 hours', now() - INTERVAL '10 minutes') RETURNING id INTO h3;
  UPDATE public.hikes SET status = 'closed', closed_at = now(), closed_reason = 'home' WHERE id = h3;
  INSERT INTO public.hikes (owner_id, route, expected_return, started_at, alert_sent_at)
  VALUES (friend, '[{"lat":50,"lng":24}]', now(), now() - INTERVAL '5 hours', now()) RETURNING id INTO h4;
  UPDATE public.hikes SET status = 'closed', closed_at = now(), closed_reason = 'home' WHERE id = h4;
  INSERT INTO public.hikes (owner_id, route, expected_return, started_at)
  VALUES (friend, '[{"lat":50,"lng":24}]', now(), now() - INTERVAL '5 hours') RETURNING id INTO h4;
  UPDATE public.hikes SET status = 'closed', closed_at = now(), closed_reason = 'auto' WHERE id = h4;
  IF (SELECT spores FROM public.users WHERE id = friend) <> 0 THEN
    RAISE EXCEPTION 'Test 3 failed: unsafe hike counted %', (SELECT spores FROM public.users WHERE id = friend);
  END IF;

  -- 4. трофеї: +5 за кожен, не більше 2 на добу
  INSERT INTO public.user_trophies (user_id, trophy_id) VALUES (walker, 'first_find'), (walker, 'first_hike'), (walker, 'ready_for_forest');
  IF (SELECT spores FROM public.users WHERE id = walker) <> 28 THEN
    RAISE EXCEPTION 'Test 4 failed: trophies %', (SELECT spores FROM public.users WHERE id = walker);
  END IF;

  -- 5. гість: нічого (навіть з чек-листом)
  INSERT INTO public.hikes (owner_id, route, expected_return, checklist_done)
  VALUES (guest, '[{"lat":50,"lng":24}]', now() + INTERVAL '1 hour', true);
  IF public.award_spores(guest, 'trophy', 'x', 5) OR (SELECT spores FROM public.users WHERE id = guest) <> 0 THEN
    RAISE EXCEPTION 'Test 5 failed: guest got spores';
  END IF;

  -- 6. запрошення: +50 разом із +10 рейтингу; повтор тієї самої події — нічого
  INSERT INTO public.rating_events (user_id, delta, reason, referral_invitee_id) VALUES (friend, 10, 'referral', walker);
  IF (SELECT spores FROM public.users WHERE id = friend) <> 50 THEN RAISE EXCEPTION 'Test 6a failed: referral spores'; END IF;
  IF public.award_spores(friend, 'referral', walker::text, 50) THEN RAISE EXCEPTION 'Test 6b failed: same event twice'; END IF;

  -- 7. журнал і баланс для екрана «Спори»
  r := public.my_spores(walker, 20);
  IF (r->>'balance')::int <> 28 OR jsonb_array_length(r->'history') <> 4
     OR r->'history'->0->>'reason' IS NULL THEN
    RAISE EXCEPTION 'Test 7 failed: %', r;
  END IF;
  IF (SELECT sum(delta) FROM public.spores_ledger WHERE user_id = walker) <> 28 THEN RAISE EXCEPTION 'Test 7b failed: ledger sum'; END IF;

  RAISE NOTICE 'OK спори: чек-лист, безпечний похід, трофеї, запрошення, ліміти, гість';
END $$;

-- 8. клієнт не бачить журналу й не нараховує собі сам
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM 1 FROM public.spores_ledger LIMIT 1;
    RAISE EXCEPTION 'Test 8a failed: authenticated reads spores_ledger';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.award_spores('5a000001-0000-4000-8000-0000000005a1', 'trophy', 'hack', 5);
    RAISE EXCEPTION 'Test 8b failed: authenticated can call award_spores';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE 'OK спори: лише service_role';
END $$;
RESET ROLE;

ROLLBACK;
