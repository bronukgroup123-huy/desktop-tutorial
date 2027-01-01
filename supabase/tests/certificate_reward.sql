-- ============================================================================
-- «Спори» за сертифікат знань (міграція 20261214120000)
--   без сертифіката — відмова; з сертифікатом — +50 одразу, лише раз (повтор — нічого, cron — нічого);
--   гість — відмова; вимикач — відмова й кнопки немає; доступ лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('d2000001-0000-4000-8000-0000000000c1', 'cert@test.local', false, now() - INTERVAL '30 days'),
  ('d2000002-0000-4000-8000-0000000000c2', NULL, true, now() - INTERVAL '3 days'),
  ('d2000003-0000-4000-8000-0000000000c3', 'off@test.local', false, now() - INTERVAL '30 days');

CREATE FUNCTION pg_temp.spores(p_user UUID) RETURNS INT LANGUAGE sql AS $$
  SELECT spores FROM public.users WHERE id = p_user;
$$;

DO $$
DECLARE
  acc   CONSTANT UUID := 'd2000001-0000-4000-8000-0000000000c1';
  guest CONSTANT UUID := 'd2000002-0000-4000-8000-0000000000c2';
  off   CONSTANT UUID := 'd2000003-0000-4000-8000-0000000000c3';
  res JSONB;
BEGIN
  -- 1. ще без сертифіката: стан — не забрано; забрати — not_certified, спор немає
  res := public.certificate_reward(acc, false);
  IF (res ->> 'ok')::boolean IS NOT TRUE OR (res ->> 'certified')::boolean IS DISTINCT FROM false OR (res ->> 'claimed')::boolean IS DISTINCT FROM false
     OR (res ->> 'amount')::int IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION 'Test 1 failed: %', res;
  END IF;
  res := public.certificate_reward(acc, true);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'not_certified' OR pg_temp.spores(acc) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 1b failed: %', res;
  END IF;

  -- 2. сертифікат є: +50 одразу, у журналі certificate/knowledge
  UPDATE public.users SET knowledge_certified_at = now() WHERE id = acc;
  res := public.certificate_reward(acc, true);
  IF (res ->> 'awarded')::boolean IS NOT TRUE OR (res ->> 'claimed')::boolean IS NOT TRUE OR (res ->> 'balance')::int IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION 'Test 2 failed: %', res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = acc AND reason = 'certificate' AND ref = 'knowledge' AND delta = 50) THEN
    RAISE EXCEPTION 'Test 2 failed: no ledger row';
  END IF;

  -- 3. повтор і cron — нічого більше
  res := public.certificate_reward(acc, true);
  IF (res ->> 'awarded')::boolean IS DISTINCT FROM false OR (res ->> 'claimed')::boolean IS NOT TRUE OR pg_temp.spores(acc) IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION 'Test 3 failed: %', res;
  END IF;
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(acc) <> 50 OR (SELECT count(*) FROM public.reward_claims WHERE user_id = acc AND kind = 'certificate') IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Test 3b failed: %', pg_temp.spores(acc);
  END IF;

  -- 4. гість (навіть із позначкою сертифіката) — відмова
  UPDATE public.users SET knowledge_certified_at = now() WHERE id = guest;
  res := public.certificate_reward(guest, true);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'registration_required' OR pg_temp.spores(guest) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 4 failed: %', res;
  END IF;

  -- 5. вимикач: відмова, стан — недоступно
  UPDATE public.reward_rules SET enabled = false WHERE kind = 'certificate';
  UPDATE public.users SET knowledge_certified_at = now() WHERE id = off;
  res := public.certificate_reward(off, true);
  IF (res ->> 'ok')::boolean IS DISTINCT FROM false OR res ->> 'code' IS DISTINCT FROM 'reward_disabled' OR pg_temp.spores(off) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 5 failed: %', res;
  END IF;
  IF (public.certificate_reward(off, false) ->> 'available')::boolean THEN RAISE EXCEPTION 'Test 5b failed'; END IF;

  -- 6. клієнт викликати не може
  IF has_function_privilege('authenticated', 'public.certificate_reward(uuid, boolean)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.certificate_reward(uuid, boolean)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('service_role', 'public.certificate_reward(uuid, boolean)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 6 failed: wrong grants';
  END IF;

  RAISE NOTICE 'certificate_reward: all tests passed';
END $$;

ROLLBACK;
