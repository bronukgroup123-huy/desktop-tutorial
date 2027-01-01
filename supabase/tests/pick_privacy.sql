-- ============================================================================
-- Приватність точок (міграція 20261225233000)
--   * сусідні публічні точки автора мають спільний зсув 300–500 м; інший автор і далека точка — ні;
--   * підтвердження: про відстань — лише коли решта перевірок пройдена;
--   * приватна → публічна → приватна: поширення не повертається;
--   * функції — лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email) VALUES
  ('d7000001-0000-4000-8000-0000000071a1', 'author71@test.local'),
  ('d7000002-0000-4000-8000-0000000071a2', 'other71@test.local');
INSERT INTO public.friendships (user_a, user_b, status, requested_by) VALUES
  ('d7000001-0000-4000-8000-0000000071a1', 'd7000002-0000-4000-8000-0000000071a2', 'accepted', 'd7000001-0000-4000-8000-0000000071a1');

UPDATE public.users SET rating = 5000 WHERE id = 'd7000001-0000-4000-8000-0000000071a1'; -- рівень, що дозволяє публічні точки

SET LOCAL ROLE service_role;

DO $$
DECLARE
  a CONSTANT UUID := 'd7000001-0000-4000-8000-0000000071a1';
  b CONSTANT UUID := 'd7000002-0000-4000-8000-0000000071a2';
  sp TEXT := 'boletus_edulis';
  la DOUBLE PRECISION; lo DOUBLE PRECISION; la1 DOUBLE PRECISION; lo1 DOUBLE PRECISION;
  first UUID := gen_random_uuid();
  id1 UUID; d JSONB; r JSONB;
  spot extensions.geography;
  mid extensions.geography;
BEGIN
  SELECT extensions.ST_Y(c), extensions.ST_X(c) INTO la, lo
  FROM (SELECT extensions.ST_PointOnSurface(polygon::extensions.geometry) AS c FROM public.regions ORDER BY id LIMIT 1) q;
  spot := extensions.ST_SetSRID(extensions.ST_MakePoint(lo, la), 4326)::extensions.geography;

  IF public.pick_display_from_neighbour(a, la, lo) IS NOT NULL THEN RAISE EXCEPTION 'Test 1 failed: no neighbours yet'; END IF;
  INSERT INTO public.mushroom_picks (id, user_id, geom, display_geom, mushroom_type, species_id, pick_type, verification_status)
  VALUES (first, a, spot, extensions.ST_Project(spot, 400, radians(70)), sp, sp, 'public', 'pending');

  -- ще 9 точок того самого місця (розкид GPS до ~40 м)
  FOR i IN 1..9 LOOP
    la1 := la + ((i % 3) - 1) * 0.0003; lo1 := lo + ((i / 3) - 1) * 0.0004;
    d := public.pick_display_from_neighbour(a, la1, lo1);
    INSERT INTO public.mushroom_picks (user_id, geom, display_geom, mushroom_type, species_id, pick_type, verification_status)
    VALUES (a, extensions.ST_SetSRID(extensions.ST_MakePoint(lo1, la1), 4326)::extensions.geography,
            extensions.ST_SetSRID(extensions.ST_MakePoint((d->>'lng')::float8, (d->>'lat')::float8), 4326)::extensions.geography,
            sp, sp, 'public', 'pending');
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.mushroom_picks WHERE user_id = a
             AND extensions.ST_Distance(geom, display_geom) NOT BETWEEN 300 AND 500) THEN
    RAISE EXCEPTION 'Test 2 failed: shift out of 300-500 m';
  END IF;
  -- середнє показаних місць лишається далеко від справжнього
  SELECT extensions.ST_Centroid(extensions.ST_Collect(display_geom::extensions.geometry))::extensions.geography INTO mid
  FROM public.mushroom_picks WHERE user_id = a;
  IF extensions.ST_Distance(mid, spot) < 300 THEN RAISE EXCEPTION 'Test 3 failed: % m', extensions.ST_Distance(mid, spot); END IF;

  -- видалена точка й далі задає зсув; інший автор і далеке місце — власний
  UPDATE public.mushroom_picks SET deleted_at = now() WHERE user_id = a;
  IF public.pick_display_from_neighbour(a, la, lo) IS NULL THEN RAISE EXCEPTION 'Test 4 failed: deleted pick ignored'; END IF;
  IF public.pick_display_from_neighbour(b, la, lo) IS NOT NULL THEN RAISE EXCEPTION 'Test 5 failed: shift shared between authors'; END IF;
  IF public.pick_display_from_neighbour(a, la + 0.02, lo) IS NOT NULL THEN RAISE EXCEPTION 'Test 6 failed: far pick'; END IF;
  UPDATE public.mushroom_picks SET deleted_at = NULL WHERE id = first;

  -- усі точки сховано — опублікувати знову можна лише з тим самим показаним місцем
  UPDATE public.mushroom_picks SET pick_type = 'private', display_geom = NULL WHERE user_id = a;
  d := public.pick_display_from_neighbour(a, la, lo);
  IF d IS NULL OR extensions.ST_Distance(extensions.ST_Project(spot, 400, radians(70)),
       extensions.ST_SetSRID(extensions.ST_MakePoint((d->>'lng')::float8, (d->>'lat')::float8), 4326)::extensions.geography) > 1 THEN
    RAISE EXCEPTION 'Test 6b failed: republished pick moved: %', d;
  END IF;
  UPDATE public.mushroom_picks SET pick_type = 'public', display_geom = extensions.ST_Project(geom, 400, radians(70)) WHERE user_id = a;

  -- фото без перевіреного місця: причина однакова поруч і далеко
  FOR i IN 0..1 LOOP
    id1 := gen_random_uuid();
    INSERT INTO public.mushroom_picks (id, user_id, geom, display_geom, mushroom_type, species_id, pick_type, verification_status, ai_check)
    VALUES (id1, b, extensions.ST_Project(spot, 50 + i * 3000, 0), extensions.ST_Project(spot, 400, 0), sp, sp, 'public', 'pending',
            '{"exif":{"verified":false},"location":{"mocked":false}}');
    r := public.confirm_pick(b, first, id1);
    IF r->>'reason' IS DISTINCT FROM 'exif_unverified' THEN RAISE EXCEPTION 'Test 7 failed (%): %', i, r; END IF;
  END LOOP;

  -- поширення: приватна → публічна → приватна
  id1 := gen_random_uuid();
  INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, species_id, pick_type, verification_status)
  VALUES (id1, a, spot, sp, sp, 'private', 'pending');
  r := public.share_pick(a, id1, ARRAY[b]);
  IF public.pick_shared_with(id1, b) IS NOT TRUE THEN RAISE EXCEPTION 'Test 8 failed: %', r; END IF;
  r := public.update_pick(a, id1, 'public', false, NULL, la + 0.0036, lo, '{"subject":"mushroom"}');
  IF (r->>'ok')::boolean IS NOT TRUE OR public.pick_shared_with(id1, b) IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 9 failed: %', r; END IF;
  r := public.update_pick(a, id1, 'private');
  IF (r->>'ok')::boolean IS NOT TRUE OR public.pick_shared_with(id1, b) IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 10 failed: old share came back'; END IF;
  r := public.share_pick(a, id1, ARRAY[b]);
  IF public.pick_shared_with(id1, b) IS NOT TRUE THEN RAISE EXCEPTION 'Test 11 failed: cannot share again: %', r; END IF;

  -- зсув у межах лісу (20261231100000): усі зсуви автора поруч, однакові — раз; своя точка — перша; чужих немає
  IF public.pick_neighbour_displays(b, la + 0.05, lo) IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'Test 12 failed: far'; END IF;
  r := public.pick_neighbour_displays(a, la, lo, first);
  IF (r->0->>'own')::boolean IS NOT TRUE OR (r->0->>'shift_m')::float8 NOT BETWEEN 399 AND 401
     OR extensions.ST_Distance(extensions.ST_Project(spot, 400, radians(70)),
          extensions.ST_SetSRID(extensions.ST_MakePoint((r->0->>'lng')::float8, (r->0->>'lat')::float8), 4326)::extensions.geography) > 1 THEN
    RAISE EXCEPTION 'Test 13 failed: own shift: %', r;
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(r) e WHERE NOT (e->>'own')::boolean AND (e->>'shift_m')::float8 BETWEEN 399 AND 401) > 2 THEN
    RAISE EXCEPTION 'Test 14 failed: the same shift repeated: %', r;
  END IF;
  -- мітка сусідньої точки — там, де її справді показано
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r) e JOIN public.mushroom_picks p ON p.user_id = a AND p.display_geom IS NOT NULL
      AND extensions.ST_Distance(p.display_geom, extensions.ST_SetSRID(extensions.ST_MakePoint((e->>'label_lng')::float8,
          (e->>'label_lat')::float8), 4326)::extensions.geography) < 1
      WHERE NOT (e->>'own')::boolean) THEN RAISE EXCEPTION 'Test 15a failed: label: %', r; END IF;
  IF jsonb_array_length(r) > 6 THEN RAISE EXCEPTION 'Test 15 failed: %', r; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(public.pick_neighbour_displays(b, la, lo)) e
             WHERE abs((e->>'shift_m')::float8 - 402) < 0.1) THEN RAISE EXCEPTION 'Test 16 failed: shift of another author'; END IF;
  RESET ROLE;
  IF has_function_privilege('authenticated', 'public.pick_neighbour_displays(uuid,double precision,double precision,uuid)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.pick_neighbour_displays(uuid,double precision,double precision,uuid)', 'EXECUTE') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 17 failed: clients can read shifts';
  END IF;

  RAISE NOTICE 'OK приватність точок';
END $$;

RESET ROLE;
DO $$
BEGIN
  IF has_table_privilege('authenticated', 'public.pick_shifts', 'SELECT') IS DISTINCT FROM FALSE OR has_table_privilege('anon', 'public.pick_shifts', 'SELECT') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'shift of public picks is readable by clients';
  END IF;
  IF has_function_privilege('authenticated', 'public.pick_display_from_neighbour(uuid,double precision,double precision)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('anon', 'public.pick_display_from_neighbour(uuid,double precision,double precision)', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('authenticated', 'public.confirm_pick(uuid,uuid,uuid)', 'EXECUTE') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 12 failed: client can call server functions';
  END IF;
END $$;

ROLLBACK;
