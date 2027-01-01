-- ============================================================================
-- Ліміт посилань на завантаження фото (міграція 20261225234000)
--   * 30 різних файлів за 24 години на людину; повтор того самого файлу не рахується;
--   * через добу місце звільняється; ліміт однієї людини не зачіпає іншу; клієнт функцію й таблицю не бачить.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email) VALUES
  ('d8000001-0000-4000-8000-000000000001', 'upload1@test.local'),
  ('d8000002-0000-4000-8000-000000000002', 'upload2@test.local');

SET LOCAL ROLE service_role;
DO $$
DECLARE
  a CONSTANT UUID := 'd8000001-0000-4000-8000-000000000001';
  b CONSTANT UUID := 'd8000002-0000-4000-8000-000000000002';
BEGIN
  FOR i IN 1..30 LOOP
    IF public.take_pick_upload(a, 'f' || i) IS NOT TRUE THEN RAISE EXCEPTION 'Test 1 failed at %', i; END IF;
  END LOOP;
  IF public.take_pick_upload(a, 'f31') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 2 failed: 31st file allowed'; END IF;
  IF public.take_pick_upload(a, 'f7') IS NOT TRUE THEN RAISE EXCEPTION 'Test 3 failed: retry refused'; END IF;
  IF public.take_pick_upload(b, 'f1') IS NOT TRUE THEN RAISE EXCEPTION 'Test 4 failed: other user blocked'; END IF;
END $$;
RESET ROLE;

UPDATE public.pick_upload_grants SET created_at = now() - INTERVAL '25 hours'
WHERE user_id = 'd8000001-0000-4000-8000-000000000001' AND path IN ('f1', 'f2');

SET LOCAL ROLE service_role;
DO $$
DECLARE a CONSTANT UUID := 'd8000001-0000-4000-8000-000000000001';
BEGIN
  IF NOT (public.take_pick_upload(a, 'f31') AND public.take_pick_upload(a, 'f32')) OR public.take_pick_upload(a, 'f33') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 5 failed: day window';
  END IF;
END $$;
RESET ROLE;

DO $$
BEGIN
  IF has_function_privilege('authenticated', 'public.take_pick_upload(uuid,text)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.take_pick_upload(uuid,text)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_table_privilege('authenticated', 'public.pick_upload_grants', 'SELECT') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 6 failed: client access';
  END IF;
  RAISE NOTICE 'OK ліміт завантажень';
END $$;

ROLLBACK;
