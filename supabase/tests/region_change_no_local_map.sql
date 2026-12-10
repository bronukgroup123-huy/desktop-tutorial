-- ============================================================================
-- region_change_log.source = 'no_local_map' (міграція 20261210120000)
--   нове значення приймається, старі лишаються, невідоме — ні. Самодостатній тест: ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('e1000002-0000-4000-8000-0000000000e2', 'rc2@test.local', false, now() - INTERVAL '30 days');

DO $$
DECLARE
  u CONSTANT UUID := 'e1000002-0000-4000-8000-0000000000e2';
  r1 INT;
  r2 INT;
  failed BOOLEAN := false;
BEGIN
  SELECT id INTO r1 FROM public.regions ORDER BY id LIMIT 1;
  SELECT id INTO r2 FROM public.regions WHERE id <> r1 ORDER BY id LIMIT 1;

  -- 1. no_local_map приймається
  INSERT INTO public.region_change_log (user_id, old_region_id, new_region_id, source)
  VALUES (u, r1, r2, 'no_local_map');
  IF NOT EXISTS (SELECT 1 FROM public.region_change_log WHERE user_id = u AND source = 'no_local_map') THEN
    RAISE EXCEPTION 'Test 1 failed: no_local_map not stored';
  END IF;

  -- 2. попередні значення лишаються допустимими
  INSERT INTO public.region_change_log (user_id, old_region_id, new_region_id, source)
  VALUES (u, r2, r1, 'before_map'), (u, r1, r2, 'onboarding_fix');

  -- 3. невідоме значення — ні
  BEGIN
    INSERT INTO public.region_change_log (user_id, old_region_id, new_region_id, source)
    VALUES (u, r2, r1, 'whatever');
  EXCEPTION WHEN check_violation THEN failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Test 3 failed: unknown source accepted'; END IF;

  RAISE NOTICE 'region_change_no_local_map: all tests passed';
END $$;

ROLLBACK;
