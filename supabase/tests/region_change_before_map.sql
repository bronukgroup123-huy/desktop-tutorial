-- ============================================================================
-- region_change_log.source = 'before_map' (міграція 20261206140000)
--   нове значення приймається, невідоме — ні. Самодостатній тест: ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('e1000001-0000-4000-8000-0000000000e1', 'rc@test.local', false, now() - INTERVAL '30 days');

DO $$
DECLARE
  u CONSTANT UUID := 'e1000001-0000-4000-8000-0000000000e1';
  r1 INT;
  r2 INT;
  failed BOOLEAN := false;
BEGIN
  SELECT id INTO r1 FROM public.regions ORDER BY id LIMIT 1;
  SELECT id INTO r2 FROM public.regions WHERE id <> r1 ORDER BY id LIMIT 1;

  -- 1. before_map приймається
  INSERT INTO public.region_change_log (user_id, old_region_id, new_region_id, source)
  VALUES (u, r1, r2, 'before_map');
  IF NOT EXISTS (SELECT 1 FROM public.region_change_log WHERE user_id = u AND source = 'before_map') THEN
    RAISE EXCEPTION 'Test 1 failed: before_map not stored';
  END IF;

  -- 2. невідоме значення — ні
  BEGIN
    INSERT INTO public.region_change_log (user_id, old_region_id, new_region_id, source)
    VALUES (u, r2, r1, 'whatever');
  EXCEPTION WHEN check_violation THEN failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Test 2 failed: unknown source accepted'; END IF;

  RAISE NOTICE 'region_change_before_map: all tests passed';
END $$;

ROLLBACK;
