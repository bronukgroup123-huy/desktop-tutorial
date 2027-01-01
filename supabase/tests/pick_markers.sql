-- ============================================================================
-- B9.6 значки точок (міграція 20261206100000): get_picks_map віддає `marker_item` —
-- вибраний значок АВТОРА, лише на приватній точці, яку бачить автор або друг, з яким поділилися.
--   * автор: приватна — свій значок; публічна — стандартна (null);
--   * друг, з яким поділилися: значок автора; чужа людина бачить публічну — null;
--   * не вибрано / товар вимкнено — null.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email) VALUES
  ('e6000001-0000-4000-8000-0000000096e1', 'mk-owner@test.local'),
  ('e6000002-0000-4000-8000-0000000096e2', 'mk-friend@test.local'),
  ('e6000003-0000-4000-8000-0000000096e3', 'mk-stranger@test.local');
UPDATE public.users SET handle = 'Марко', handle_key = 'марко' WHERE id = 'e6000001-0000-4000-8000-0000000096e1';
INSERT INTO public.friendships (user_a, user_b, status, requested_by) VALUES
  ('e6000001-0000-4000-8000-0000000096e1', 'e6000002-0000-4000-8000-0000000096e2', 'accepted',
   'e6000001-0000-4000-8000-0000000096e1');
-- автор купив і вибрав червоний значок; друг — синій (на точці автора має бути червоний)
INSERT INTO public.user_items (user_id, item_id, price) VALUES
  ('e6000001-0000-4000-8000-0000000096e1', 'marker_red', 30),
  ('e6000002-0000-4000-8000-0000000096e2', 'marker_blue', 30);
INSERT INTO public.user_equipped (user_id, kind, item_id) VALUES
  ('e6000001-0000-4000-8000-0000000096e1', 'pick_marker', 'marker_red'),
  ('e6000002-0000-4000-8000-0000000096e2', 'pick_marker', 'marker_blue');

SET LOCAL ROLE service_role;

DO $$
DECLARE
  o  CONSTANT UUID := 'e6000001-0000-4000-8000-0000000096e1';
  f  CONSTANT UUID := 'e6000002-0000-4000-8000-0000000096e2';
  st CONSTANT UUID := 'e6000003-0000-4000-8000-0000000096e3';
  rid INT; la DOUBLE PRECISION; lo DOUBLE PRECISION;
  priv UUID := gen_random_uuid();
  pub  UUID := gen_random_uuid();
  r JSONB;
BEGIN
  SELECT r2.id, extensions.ST_Y(extensions.ST_PointOnSurface(r2.polygon::extensions.geometry)),
         extensions.ST_X(extensions.ST_PointOnSurface(r2.polygon::extensions.geometry))
    INTO rid, la, lo FROM public.regions r2 ORDER BY r2.id LIMIT 1;
  INSERT INTO public.mushroom_picks (id, user_id, geom, display_geom, mushroom_type, species_id, pick_type,
                                     verification_status)
  VALUES
    (priv, o, extensions.ST_SetSRID(extensions.ST_MakePoint(lo, la), 4326)::extensions.geography,
     extensions.ST_SetSRID(extensions.ST_MakePoint(lo + 0.004, la), 4326)::extensions.geography,
     'boletus_edulis', 'boletus_edulis', 'private', 'pending'),
    (pub, o, extensions.ST_SetSRID(extensions.ST_MakePoint(lo + 0.01, la), 4326)::extensions.geography,
     extensions.ST_SetSRID(extensions.ST_MakePoint(lo + 0.014, la), 4326)::extensions.geography,
     'boletus_edulis', 'boletus_edulis', 'public', 'pending');

  -- 1. автор: приватна — свій значок, публічна — стандартна
  SELECT x INTO r FROM jsonb_array_elements(public.get_picks_map(o, rid, NULL, NULL, NULL, NULL, true, 500)) x
    WHERE x->>'id' = priv::text;
  IF r->>'marker_item' IS DISTINCT FROM 'marker_red' THEN RAISE EXCEPTION 'Test 1a failed: %', r; END IF;
  SELECT x INTO r FROM jsonb_array_elements(public.get_picks_map(o, rid, NULL, NULL, NULL, NULL, true, 500)) x
    WHERE x->>'id' = pub::text;
  IF r IS NULL OR r->>'marker_item' IS NOT NULL THEN RAISE EXCEPTION 'Test 1b failed: %', r; END IF;

  -- 2. друг, з яким поділилися, бачить значок автора (не свій)
  r := public.share_pick(o, priv, ARRAY[f]);
  IF r->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Test 2 setup failed: %', r; END IF;
  SELECT x INTO r FROM jsonb_array_elements(public.get_picks_map(f, rid, NULL, NULL, NULL, NULL, false, 500)) x
    WHERE x->>'id' = priv::text;
  IF r->>'marker_item' IS DISTINCT FROM 'marker_red' THEN RAISE EXCEPTION 'Test 2a failed: %', r; END IF;
  SELECT x INTO r FROM jsonb_array_elements(public.get_picks_map(f, rid, NULL, NULL, NULL, NULL, false, 500)) x
    WHERE x->>'id' = pub::text;
  IF r IS NULL OR r->>'marker_item' IS NOT NULL THEN RAISE EXCEPTION 'Test 2b failed: %', r; END IF;

  -- 3. чужа людина: публічна — стандартна, приватної не бачить
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(public.get_picks_map(st, rid, NULL, NULL, NULL, NULL, false, 500)) x
             WHERE x->>'id' = priv::text OR x->>'marker_item' IS NOT NULL) THEN
    RAISE EXCEPTION 'Test 3 failed';
  END IF;
  RAISE NOTICE 'OK значок автора — на своїх і поширених приватних точках';
END $$;
RESET ROLE;

-- 4. товар вимкнено / значок знято — стандартний
UPDATE public.shop_items SET enabled = false WHERE id = 'marker_red';
SET LOCAL ROLE service_role;
DO $$
DECLARE rid INT;
BEGIN
  SELECT id INTO rid FROM public.regions ORDER BY id LIMIT 1;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(public.get_picks_map('e6000001-0000-4000-8000-0000000096e1', rid,
               NULL, NULL, NULL, NULL, true, 500)) x WHERE x->>'marker_item' IS NOT NULL) THEN
    RAISE EXCEPTION 'Test 4a failed: disabled item shown';
  END IF;
END $$;
RESET ROLE;
UPDATE public.shop_items SET enabled = true WHERE id = 'marker_red';
DELETE FROM public.user_equipped WHERE user_id = 'e6000001-0000-4000-8000-0000000096e1';
SET LOCAL ROLE service_role;
DO $$
DECLARE rid INT;
BEGIN
  SELECT id INTO rid FROM public.regions ORDER BY id LIMIT 1;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(public.get_picks_map('e6000002-0000-4000-8000-0000000096e2', rid,
               NULL, NULL, NULL, NULL, false, 500)) x WHERE x->>'marker_item' IS NOT NULL) THEN
    RAISE EXCEPTION 'Test 4b failed: unequipped marker shown';
  END IF;
  RAISE NOTICE 'OK вимкнений або знятий значок — стандартний';
END $$;
RESET ROLE;

ROLLBACK;
