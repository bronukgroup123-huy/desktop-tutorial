-- ============================================================================
-- Одночасна публікація сусідніх знахідок (міграція 20270101130000)
--   * зсуви поруч змінилися, поки рахували показане місце, — нічого не записано, відповідь shift_changed;
--   * те саме з актуальними даними — записано; приватній точці й виклику без p_shift_seen звірка не потрібна;
--   * лише service_role, сигнатура одна (інакше виклик через API двозначний).
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================
BEGIN;
INSERT INTO auth.users (id, email) VALUES ('da000001-0000-4000-8000-000000000001', 'shift-race@test.local');
UPDATE public.users SET rating = 5000, home_region_id = (SELECT id FROM public.regions ORDER BY id LIMIT 1)
WHERE id = 'da000001-0000-4000-8000-000000000001';

SET LOCAL ROLE service_role;
DO $$
DECLARE
  a CONSTANT UUID := 'da000001-0000-4000-8000-000000000001';
  la DOUBLE PRECISION; lo DOUBLE PRECISION;
  stale JSONB; fresh JSONB; r JSONB;
  one UUID := gen_random_uuid(); two UUID := gen_random_uuid(); three UUID := gen_random_uuid(); mine UUID := gen_random_uuid();
BEGIN
  SELECT extensions.ST_Y(c), extensions.ST_X(c) INTO la, lo
  FROM (SELECT extensions.ST_PointOnSurface(polygon::extensions.geometry) AS c FROM public.regions ORDER BY id LIMIT 1) q;

  -- обидві публікації прочитали «поруч нічого немає»
  stale := jsonb_build_object('lat', la, 'lng', lo, 'pick_id', NULL, 'known', public.pick_neighbour_displays(a, la, lo));
  IF stale -> 'known' IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'Test 1 failed: %', stale; END IF;
  r := public.create_pick_guarded(one, a, gen_random_uuid(), la, lo, 'picks/' || one || '.jpg', 'public', 'boletus_edulis', NULL,
    '{"subject":"mushroom"}', false, now(), la + 0.0036, lo, stale);
  IF (r ->> 'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 2 failed: %', r; END IF;
  r := public.create_pick_guarded(two, a, gen_random_uuid(), la, lo, 'picks/' || two || '.jpg', 'public', 'boletus_edulis', NULL,
    '{"subject":"mushroom"}', false, now(), la - 0.0036, lo, stale);
  IF r ->> 'code' IS DISTINCT FROM 'shift_changed' OR (r ->> 'created')::boolean IS DISTINCT FROM false
     OR EXISTS (SELECT 1 FROM public.mushroom_picks WHERE id = two) THEN RAISE EXCEPTION 'Test 3 failed: %', r; END IF;

  -- перерахували зі зсувом першої точки
  fresh := jsonb_set(stale, '{known}', public.pick_neighbour_displays(a, la, lo));
  IF jsonb_array_length(fresh -> 'known') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 4 failed: %', fresh; END IF;
  r := public.create_pick_guarded(two, a, gen_random_uuid(), la, lo, 'picks/' || two || '.jpg', 'public', 'boletus_edulis', NULL,
    '{"subject":"mushroom"}', false, now(), (fresh -> 'known' -> 0 ->> 'lat')::float8, (fresh -> 'known' -> 0 ->> 'lng')::float8, fresh);
  IF (r ->> 'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 5 failed: %', r; END IF;
  IF jsonb_array_length(public.pick_neighbour_displays(a, la, lo)) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 6 failed: two shifts'; END IF;

  -- приватна точка й функція попередньої версії — без звірки
  r := public.create_pick_guarded(mine, a, gen_random_uuid(), la, lo, 'picks/' || mine || '.jpg', 'private', 'boletus_edulis', NULL, NULL, false, now(), NULL, NULL, stale);
  IF (r ->> 'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 7 failed: %', r; END IF;
  r := public.create_pick_guarded(three, a, gen_random_uuid(), la, lo, 'picks/' || three || '.jpg', 'public', 'boletus_edulis', NULL,
    '{"subject":"mushroom"}', false, now(), la + 0.0036, lo);
  IF (r ->> 'created')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 8 failed: %', r; END IF;

  -- публікація приватної точки
  stale := jsonb_set(stale, '{pick_id}', to_jsonb(mine));
  r := public.update_pick_guarded(a, mine, 'public', false, NULL, la - 0.0036, lo, '{"subject":"mushroom"}', stale);
  IF r ->> 'code' IS DISTINCT FROM 'shift_changed' OR (SELECT pick_type::text FROM public.mushroom_picks WHERE id = mine) IS DISTINCT FROM 'private' THEN
    RAISE EXCEPTION 'Test 9 failed: %', r;
  END IF;
  fresh := jsonb_set(stale, '{known}', public.pick_neighbour_displays(a, la, lo, mine));
  r := public.update_pick_guarded(a, mine, 'public', false, NULL, (fresh -> 'known' -> 0 ->> 'lat')::float8, (fresh -> 'known' -> 0 ->> 'lng')::float8,
    '{"subject":"mushroom"}', fresh);
  IF (r ->> 'ok')::boolean IS NOT TRUE OR jsonb_array_length(public.pick_neighbour_displays(a, la, lo)) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 10 failed: %', r; END IF;
  r := public.update_pick_guarded(a, mine, NULL, true, 'опис', NULL, NULL, NULL, NULL);
  IF (r ->> 'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'Test 11 failed: %', r; END IF;
END $$;
RESET ROLE;

DO $$
DECLARE f RECORD; n INTEGER := 0;
BEGIN
  FOR f IN SELECT p.oid, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
           AND p.proname IN ('create_pick_guarded', 'update_pick_guarded', 'pick_shift_seen_current') LOOP
    n := n + 1;
    IF has_function_privilege('anon', f.oid, 'EXECUTE') IS DISTINCT FROM false OR has_function_privilege('authenticated', f.oid, 'EXECUTE') IS DISTINCT FROM false
       OR has_function_privilege('service_role', f.oid, 'EXECUTE') IS DISTINCT FROM (f.proname <> 'pick_shift_seen_current') THEN
      RAISE EXCEPTION 'Test 12 failed: %', f.proname;
    END IF;
  END LOOP;
  IF n IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'Test 13 failed: % functions', n; END IF;
  RAISE NOTICE 'pick_shift_concurrency: OK';
END $$;
ROLLBACK;
