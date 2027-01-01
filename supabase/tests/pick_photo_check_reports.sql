-- ============================================================================
-- Tests for 20261227100000_pick_photo_check_reports.sql (транзакція з ROLLBACK)
--   * публікація — лише з перевіреним фото; «не гриб» лишається приватним;
--   * скарга на фото: лише чуже, публічне, у своїй області; три різні зареєстровані людини ховають
--     тільки фото; гість не рахується; повторна скарга не додає голосу; повернуте фото — не ховається знову.
-- ============================================================================
BEGIN;

INSERT INTO auth.users (id, email, is_anonymous)
SELECT ('cccc000' || i || '-0000-4000-8000-00000000f00' || i)::uuid, CASE WHEN i < 9 THEN 'photo' || i || '@test.local' END, i = 9
FROM generate_series(1, 9) i;
UPDATE public.users SET home_region_id = (SELECT r.id FROM public.regions r
  WHERE extensions.ST_Intersects(r.polygon, extensions.ST_SetSRID(extensions.ST_MakePoint(30.51, 50.41), 4326)) ORDER BY id LIMIT 1)
WHERE id::text LIKE 'cccc000%';
INSERT INTO public.rating_events (user_id, delta, reason)
SELECT 'cccc0001-0000-4000-8000-00000000f001', 1, 'pick_exif' FROM generate_series(1, 201);

SET LOCAL ROLE service_role;
DO $$
DECLARE
  owner CONSTANT uuid := 'cccc0001-0000-4000-8000-00000000f001';
  guest CONSTANT uuid := 'cccc0009-0000-4000-8000-00000000f009';
  ai CONSTANT jsonb := '{"subject":"mushroom","top":[{"species_id":"boletus_edulis","level":"high"}],"match":true,"twin_alert":false}';
  pick uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  region int := (SELECT home_region_id FROM public.users WHERE id = owner);
  u uuid[] := ARRAY(SELECT ('cccc000' || i || '-0000-4000-8000-00000000f00' || i)::uuid FROM generate_series(1, 8) i);
  before int;
  res jsonb;
  extra uuid;
BEGIN
  IF region IS NULL THEN RAISE EXCEPTION 'FAIL фікстура: немає області'; END IF;

  -- 1. публікація
  PERFORM public.create_pick(pick, owner, gen_random_uuid(), 50.4, 30.5, 'picks/a.jpg', 'private', 'boletus_edulis', NULL,
    '{"exif":{"verified":true}}');
  res := public.update_pick(owner, pick, 'public', false, NULL, 50.41, 30.51);
  IF res->>'code' IS DISTINCT FROM 'photo_check_required' THEN RAISE EXCEPTION 'FAIL 1a: %', res; END IF;
  res := public.update_pick(owner, pick, 'public', false, NULL, 50.41, 30.51, '{"subject":"not_mushroom","top":[]}');
  IF res->>'code' IS DISTINCT FROM 'photo_not_mushroom' THEN RAISE EXCEPTION 'FAIL 1b: %', res; END IF;
  IF (SELECT pick_type <> 'private' OR ai_check ? 'subject' FROM public.mushroom_picks WHERE id = pick) THEN RAISE EXCEPTION 'FAIL 1c'; END IF;
  res := public.update_pick(owner, pick, 'public', false, NULL, 50.41, 30.51, ai);
  IF res->'pick'->>'pick_type' IS DISTINCT FROM 'public' THEN RAISE EXCEPTION 'FAIL 1d: %', res; END IF;
  IF (SELECT NOT (ai_check->'exif'->>'verified')::boolean OR ai_check->>'subject' IS DISTINCT FROM 'mushroom'
      FROM public.mushroom_picks WHERE id = pick) THEN RAISE EXCEPTION 'FAIL 1e: перевірка місця загубилась'; END IF;
  IF public.pick_photo_check('{"top":[{"species_id":"x"}]}') IS DISTINCT FROM 'mushroom' OR public.pick_photo_check('{"top":[]}') IS NOT NULL
     OR public.pick_photo_check(NULL) IS NOT NULL THEN RAISE EXCEPTION 'FAIL 1f: давні точки'; END IF;

  -- 2. хто й на що може скаржитися
  SELECT rating INTO before FROM public.users WHERE id = owner;
  IF public.report_pick_photo(owner, region, pick, 'person')->>'code' IS DISTINCT FROM 'own_pick' THEN RAISE EXCEPTION 'FAIL 2a'; END IF;
  IF public.report_pick_photo(guest, region, pick, 'person')->>'code' IS DISTINCT FROM 'registration_required' THEN RAISE EXCEPTION 'FAIL 2b'; END IF;
  IF public.report_pick_photo(u[2], NULL, pick, 'person')->>'code' IS DISTINCT FROM 'pick_not_found' THEN RAISE EXCEPTION 'FAIL 2c'; END IF;
  PERFORM public.create_pick(other, owner, gen_random_uuid(), 50.4, 30.5, 'picks/b.jpg', 'private', 'boletus_edulis');
  IF public.report_pick_photo(u[2], region, other, 'person')->>'code' IS DISTINCT FROM 'pick_not_found' THEN RAISE EXCEPTION 'FAIL 2d: приватна точка'; END IF;

  -- 3. три різні люди; повторна скарга однієї голосу не додає
  PERFORM public.report_pick_photo(u[2], region, pick, 'not_mushroom');
  PERFORM public.report_pick_photo(u[2], region, pick, 'offensive');
  res := public.report_pick_photo(u[3], region, pick, 'not_mushroom');
  IF (res->>'hidden')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'FAIL 3a: двоє сховали фото'; END IF;
  IF public.get_pick_card(u[2], region, pick)->>'photo_path' IS NULL
     OR NOT (public.get_pick_card(u[2], region, pick)->>'photo_reported_by_me')::boolean THEN RAISE EXCEPTION 'FAIL 3b'; END IF;
  res := public.report_pick_photo(u[4], region, pick, 'person');
  IF (res->>'hidden')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'FAIL 3c: %', res; END IF;

  -- 4. сховано лише фото: точка, статус і бали ті самі; автор своє фото бачить
  res := public.get_pick_card(u[5], region, pick);
  IF res IS NULL OR res->>'photo_path' IS NOT NULL OR (res->>'photo_hidden')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'FAIL 4a: %', res; END IF;
  IF public.get_pick_card(owner, region, pick)->>'photo_path' IS DISTINCT FROM 'picks/a.jpg' THEN RAISE EXCEPTION 'FAIL 4b'; END IF;
  IF (SELECT pick_type <> 'public' OR verification_status <> 'pending' FROM public.mushroom_picks WHERE id = pick)
     OR (SELECT rating FROM public.users WHERE id = owner) IS DISTINCT FROM before THEN RAISE EXCEPTION 'FAIL 4c: змінилась точка або бали'; END IF;

  -- 5. людина повернула фото: старі скарги не рахуються
  IF (SELECT reasons <> '{"person": 1, "not_mushroom": 2}'::jsonb OR photo <> 'picks/a.jpg' FROM public.hidden_pick_photos() WHERE pick_id = pick) IS DISTINCT FROM false
    THEN RAISE EXCEPTION 'FAIL 5a: %', (SELECT to_jsonb(h) FROM public.hidden_pick_photos() h WHERE pick_id = pick); END IF;
  IF public.restore_pick_photo(pick) IS NOT TRUE THEN RAISE EXCEPTION 'FAIL 5b'; END IF;
  IF public.restore_pick_photo(pick) IS DISTINCT FROM FALSE OR EXISTS (SELECT 1 FROM public.hidden_pick_photos() WHERE pick_id = pick) THEN RAISE EXCEPTION 'FAIL 5c'; END IF;
  IF public.get_pick_card(u[5], region, pick)->>'photo_path' IS NULL THEN RAISE EXCEPTION 'FAIL 5d: фото не повернулось'; END IF;
  IF has_function_privilege('anon', 'public.restore_pick_photo(uuid)', 'EXECUTE') IS DISTINCT FROM FALSE OR has_function_privilege('authenticated', 'public.restore_pick_photo(uuid)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.hidden_pick_photos()', 'EXECUTE') IS DISTINCT FROM FALSE OR has_function_privilege('authenticated', 'public.hidden_pick_photos()', 'EXECUTE') IS DISTINCT FROM FALSE
    THEN RAISE EXCEPTION 'FAIL 5e: перегляд фото доступний клієнту'; END IF;
  res := public.report_pick_photo(u[2], region, pick, 'person');
  IF (res->>'hidden')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'FAIL 5'; END IF;

  -- 6. не більше 10 нових скарг за добу
  FOR i IN 1..10 LOOP
    extra := gen_random_uuid();
    INSERT INTO public.mushroom_picks (id, user_id, geom, display_geom, photo_url, mushroom_type, species_id, pick_type)
    SELECT extra, owner, geom, display_geom, 'picks/c.jpg', mushroom_type, species_id, 'public' FROM public.mushroom_picks WHERE id = pick;
    res := public.report_pick_photo(u[6], region, extra, 'not_own');
    IF (res->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'FAIL 6a: %', res; END IF;
  END LOOP;
  IF public.report_pick_photo(u[6], region, pick, 'not_own')->>'code' IS DISTINCT FROM 'report_limit_reached' THEN RAISE EXCEPTION 'FAIL 6b'; END IF;

  -- 7. експорт моїх даних
  IF jsonb_array_length(public.export_user_data(u[6])->'photo_reports') IS DISTINCT FROM 10 THEN RAISE EXCEPTION 'FAIL 7'; END IF;
  RAISE NOTICE 'OK перевірка фото перед публікацією і скарги на фото';
END $$;
RESET ROLE;

ROLLBACK;
