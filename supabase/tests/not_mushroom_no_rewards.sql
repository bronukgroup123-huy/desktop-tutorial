-- ============================================================================
-- Фото без гриба не дає нагород (міграція 20261227110000)
--   «не гриб» → точку створено, але без бала, трофеїв і «спор» за знахідки; «не впевнений», неперевірене й старе
--   фото — рахуються; підтверджену людьми точку ШІ не скасовує.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('dddd0001-0000-4000-8000-00000000f001', 'nm1@test.local', false, now() - INTERVAL '30 days');

DO $$
DECLARE
  u CONSTANT UUID := 'dddd0001-0000-4000-8000-00000000f001';
  subjects CONSTANT TEXT[] := ARRAY['not_mushroom', 'mushroom', 'unclear', NULL];
  res JSONB;
  pick UUID;
  bad UUID;
  points INT;
  finds INT;
BEGIN
  FOR i IN 1..4 LOOP
    pick := gen_random_uuid();
    res := public.create_pick(pick, u, gen_random_uuid(), 50.4, 30.5, 'picks/x.jpg', 'private', 'boletus_edulis', NULL,
      jsonb_strip_nulls(jsonb_build_object('exif', jsonb_build_object('verified', true), 'subject', subjects[i], 'top', '[]'::jsonb)));
    IF (res ->> 'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 1 failed: %', res; END IF;
    IF i = 1 THEN bad := pick; END IF;
    SELECT count(*) INTO points FROM public.rating_events WHERE user_id = u;
    SELECT count(*) INTO finds FROM public.trophy_finds(u);
    -- перша («не гриб») не рахується ніде, кожна наступна — рівно раз
    IF points IS DISTINCT FROM i - 1 OR finds IS DISTINCT FROM i - 1 OR public.reward_valid_finds(u, now()) IS DISTINCT FROM i - 1 THEN
      RAISE EXCEPTION 'Test 2 failed: subject=%, points=%, finds=%', subjects[i], points, finds;
    END IF;
    IF i = 1 THEN
      PERFORM public.queue_milestone_reward_claims(u);
      IF EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = u AND kind = 'first_find') THEN
        RAISE EXCEPTION 'Test 3 failed: spores for a photo without a mushroom';
      END IF;
    END IF;
  END LOOP;
  PERFORM public.queue_milestone_reward_claims(u);
  IF NOT EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = u AND kind = 'first_find') THEN
    RAISE EXCEPTION 'Test 4 failed: the first real find is not rewarded';
  END IF;

  -- людина підтвердила точку — рахується, хоч ШІ й не побачив гриба
  UPDATE public.mushroom_picks SET verification_status = 'verified' WHERE id = bad;
  IF (SELECT count(*) FROM public.trophy_finds(u)) IS DISTINCT FROM 4 THEN RAISE EXCEPTION 'Test 5 failed'; END IF;

  -- без EXIF не рахується нічого
  IF public.pick_photo_counts('{"subject":"mushroom"}', 'verified') IS DISTINCT FROM FALSE OR public.pick_photo_counts(NULL, 'verified') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 6 failed';
  END IF;
  IF has_function_privilege('authenticated', 'public.pick_photo_counts(jsonb, text)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('authenticated', 'public.trophy_finds(uuid)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('authenticated', 'public.queue_milestone_reward_claims(uuid)', 'EXECUTE') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 7 failed: client may run server functions';
  END IF;
END $$;

ROLLBACK;
