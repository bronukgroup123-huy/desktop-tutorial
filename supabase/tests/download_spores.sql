-- ============================================================================
-- «Спори» за завантаження для офлайну (міграція 20261206120000)
--   акаунт: +10 одразу за кожне з трьох, повтор — нічого; гість: лише подія, після входу — cron
--   нараховує; невідомий вид — помилка; вимикач; доступ лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('d1000001-0000-4000-8000-0000000000d1', 'acc@test.local', false, now() - INTERVAL '30 days'),
  ('d1000002-0000-4000-8000-0000000000d2', NULL, true, now() - INTERVAL '3 days'),
  ('d1000003-0000-4000-8000-0000000000d3', 'off@test.local', false, now() - INTERVAL '30 days');

UPDATE public.reward_rules SET starts_at = now() - INTERVAL '1 day' WHERE kind = 'download';

CREATE FUNCTION pg_temp.spores(p_user UUID) RETURNS INT LANGUAGE sql AS $$
  SELECT spores FROM public.users WHERE id = p_user;
$$;

DO $$
DECLARE
  acc   CONSTANT UUID := 'd1000001-0000-4000-8000-0000000000d1';
  guest CONSTANT UUID := 'd1000002-0000-4000-8000-0000000000d2';
  off   CONSTANT UUID := 'd1000003-0000-4000-8000-0000000000d3';
  res JSONB;
  failed BOOLEAN;
BEGIN
  -- 1. акаунт: карта → +10 одразу, у журналі download/basemap
  res := public.record_download(acc, 'basemap');
  IF (res ->> 'awarded')::boolean IS NOT TRUE OR (res ->> 'amount')::int IS DISTINCT FROM 10 OR (res ->> 'balance')::int IS DISTINCT FROM 10 THEN
    RAISE EXCEPTION 'Test 1 failed: %', res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = acc AND reason = 'download' AND ref = 'basemap' AND delta = 10) THEN
    RAISE EXCEPTION 'Test 1 failed: no ledger row';
  END IF;

  -- 2. повтор того самого — нічого
  res := public.record_download(acc, 'basemap');
  IF (res ->> 'awarded')::boolean IS DISTINCT FROM false OR pg_temp.spores(acc) IS DISTINCT FROM 10 THEN RAISE EXCEPTION 'Test 2 failed: %', res; END IF;

  -- 3. фото довідника й ШІ — ще по 10, разом 30; далі — стеля
  PERFORM public.record_download(acc, 'catalog_photos');
  res := public.record_download(acc, 'ai_model');
  IF pg_temp.spores(acc) IS DISTINCT FROM 30 OR (res ->> 'balance')::int IS DISTINCT FROM 30 THEN RAISE EXCEPTION 'Test 3 failed: %', pg_temp.spores(acc); END IF;
  PERFORM public.queue_download_reward_claims();
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(acc) IS DISTINCT FROM 30 THEN RAISE EXCEPTION 'Test 3b failed: cron added more'; END IF;

  -- 4. гість: подія є, спор немає, заявки немає
  res := public.record_download(guest, 'basemap');
  IF (res ->> 'guest')::boolean IS NOT TRUE OR (res ->> 'awarded')::boolean IS DISTINCT FROM false OR pg_temp.spores(guest) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 4 failed: %', res;
  END IF;
  PERFORM public.queue_download_reward_claims();
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(guest) <> 0 OR EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = guest) THEN
    RAISE EXCEPTION 'Test 4b failed: guest got spores';
  END IF;

  -- 5. гість увійшов через Google — cron нараховує за давнє завантаження
  UPDATE auth.users SET is_anonymous = false, email = 'g@test.local' WHERE id = guest;
  PERFORM public.queue_download_reward_claims();
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(guest) IS DISTINCT FROM 10 THEN RAISE EXCEPTION 'Test 5 failed: %', pg_temp.spores(guest); END IF;

  -- 6. невідомий вид — помилка, нічого не записано
  failed := false;
  BEGIN
    PERFORM public.record_download(acc, 'everything');
  EXCEPTION WHEN invalid_parameter_value THEN failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Test 6 failed: unknown item accepted'; END IF;

  -- 7. вимикач: подія записується, спори — ні
  UPDATE public.reward_rules SET enabled = false WHERE kind = 'download';
  res := public.record_download(off, 'basemap');
  IF (res ->> 'awarded')::boolean IS DISTINCT FROM false OR pg_temp.spores(off) IS DISTINCT FROM 0
     OR NOT EXISTS (SELECT 1 FROM public.download_events WHERE user_id = off AND item = 'basemap') THEN
    RAISE EXCEPTION 'Test 7 failed: %', res;
  END IF;
  UPDATE public.reward_rules SET enabled = true WHERE kind = 'download';

  -- 8. екран «Спори»: правило видно серед «за що»
  IF ((public.my_spores(acc, 20) -> 'rules') @> '[{"kind": "download", "amount": 10}]') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 8 failed: rule not in my_spores';
  END IF;

  -- 9. доступ: клієнт не може ні записати подію, ні нарахувати; service_role — лише записати
  IF has_function_privilege('authenticated', 'public.record_download(uuid, text)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.record_download(uuid, text)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('service_role', 'public.queue_download_reward_claims()', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('service_role', 'public.record_download(uuid, text)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 9 failed: function privileges';
  END IF;
  IF has_table_privilege('authenticated', 'public.download_events', 'SELECT') IS DISTINCT FROM FALSE
     OR has_table_privilege('authenticated', 'public.download_events', 'INSERT') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 9 failed: table privileges';
  END IF;

  RAISE NOTICE 'download_spores: all tests passed';
END $$;

ROLLBACK;
