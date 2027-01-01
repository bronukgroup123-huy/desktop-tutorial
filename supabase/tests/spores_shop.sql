-- ============================================================================
-- B9.6b: «Лавка» (міграція 20261203100000)
--   купити: списання з журналу, назавжди, одразу вибрано; повтор — already_owned; не вистачає —
--   not_enough_spores без змін; вимкнений / невідомий — item_not_found; не в сезон — out_of_season;
--   гість — registration_required; вибрати лише своє й на свій вид, NULL — стандартний;
--   куплене лишається, коли товар вимкнули; лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('d9000001-0000-4000-8000-0000000097a1', 'buyer@test.local', false, now() - INTERVAL '30 days'),
  ('d9000002-0000-4000-8000-0000000097a2', NULL, true, now() - INTERVAL '3 days');

UPDATE public.shop_items SET enabled = true;
-- товар «не в сезон» — будь-який місяць, крім поточного
UPDATE public.shop_items
SET season_months = ARRAY[(extract(month FROM now() AT TIME ZONE 'Europe/Kyiv')::int % 12) + 1]::smallint[]
WHERE id = 'bg_winter';
UPDATE public.shop_items
SET season_months = ARRAY[extract(month FROM now() AT TIME ZONE 'Europe/Kyiv')::int]::smallint[]
WHERE id = 'bg_autumn';
UPDATE public.shop_items SET enabled = false WHERE id = 'card_winter';
-- 100 «спор» на рахунку
INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES
  ('d9000001-0000-4000-8000-0000000097a1', 100, 'safe_hike', 'test-hike');

SET LOCAL ROLE service_role;

DO $$
DECLARE
  u CONSTANT UUID := 'd9000001-0000-4000-8000-0000000097a1';
  g CONSTANT UUID := 'd9000002-0000-4000-8000-0000000097a2';
  r JSONB;
BEGIN
  -- 1. купити: −60, назавжди, одразу вибрано
  r := public.shop_buy(u, 'bg_birch_grove');
  IF r ->> 'ok' IS DISTINCT FROM 'true' OR (r ->> 'balance')::int IS DISTINCT FROM 40 THEN RAISE EXCEPTION 'Test 1a failed: %', r; END IF;
  IF (SELECT spores FROM public.users WHERE id = u) IS DISTINCT FROM 40
     OR NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = u AND reason = 'shop' AND ref = 'bg_birch_grove' AND delta = -60)
     OR (SELECT item_id FROM public.user_equipped WHERE user_id = u AND kind = 'profile_bg') IS DISTINCT FROM 'bg_birch_grove' THEN
    RAISE EXCEPTION 'Test 1b failed';
  END IF;

  -- 2. повтор — already_owned, нічого не списано
  r := public.shop_buy(u, 'bg_birch_grove');
  IF r ->> 'code' <> 'already_owned' OR (SELECT spores FROM public.users WHERE id = u) IS DISTINCT FROM 40 THEN RAISE EXCEPTION 'Test 2 failed: %', r; END IF;

  -- 3. не вистачає — not_enough_spores, баланс і куплене без змін
  r := public.shop_buy(u, 'bg_fireflies');
  IF r ->> 'code' IS DISTINCT FROM 'not_enough_spores' OR (r ->> 'price')::int IS DISTINCT FROM 150 OR (r ->> 'balance')::int IS DISTINCT FROM 40
     OR EXISTS (SELECT 1 FROM public.user_items WHERE user_id = u AND item_id = 'bg_fireflies') THEN
    RAISE EXCEPTION 'Test 3 failed: %', r;
  END IF;

  -- 4. вимкнений / невідомий — item_not_found; не в сезон — out_of_season; у сезон — можна
  IF public.shop_buy(u, 'card_winter') ->> 'code' IS DISTINCT FROM 'item_not_found' THEN RAISE EXCEPTION 'Test 4a failed'; END IF;
  IF public.shop_buy(u, 'nope') ->> 'code' IS DISTINCT FROM 'item_not_found' THEN RAISE EXCEPTION 'Test 4b failed'; END IF;
  IF public.shop_buy(u, 'bg_winter') ->> 'code' IS DISTINCT FROM 'out_of_season' THEN RAISE EXCEPTION 'Test 4c failed'; END IF;
  -- у сезон — проходить перевірку сезону (далі зупиняє лише нестача «спор»)
  IF public.shop_buy(u, 'bg_autumn') ->> 'code' IS DISTINCT FROM 'not_enough_spores' THEN RAISE EXCEPTION 'Test 4d failed'; END IF;

  -- 5. гість — registration_required (ні купити, ні вибрати)
  IF public.shop_buy(g, 'marker_red') ->> 'code' IS DISTINCT FROM 'registration_required' THEN RAISE EXCEPTION 'Test 5a failed'; END IF;
  IF public.shop_equip(g, 'pick_marker', NULL) ->> 'code' IS DISTINCT FROM 'registration_required' THEN RAISE EXCEPTION 'Test 5b failed'; END IF;

  -- 6. вибір: друге куплене того ж виду замінює; чуже / не свого виду — not_owned; NULL — стандартний
  r := public.shop_buy(u, 'marker_red');                 -- 40 → 10
  IF r ->> 'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Test 6a failed: %', r; END IF;
  IF public.shop_equip(u, 'pick_marker', 'marker_gold') ->> 'code' IS DISTINCT FROM 'not_owned' THEN RAISE EXCEPTION 'Test 6b failed'; END IF;
  IF public.shop_equip(u, 'trophy_shelf', 'marker_red') ->> 'code' IS DISTINCT FROM 'not_owned' THEN RAISE EXCEPTION 'Test 6c failed'; END IF;
  IF public.shop_equip(u, 'hat', 'marker_red') ->> 'code' IS DISTINCT FROM 'invalid_kind' THEN RAISE EXCEPTION 'Test 6d failed'; END IF;
  r := public.shop_equip(u, 'profile_bg', NULL);   -- окремим оператором: інакше EXISTS бачить знімок до виклику
  IF r ->> 'ok' <> 'true' OR EXISTS (SELECT 1 FROM public.user_equipped WHERE user_id = u AND kind = 'profile_bg') THEN
    RAISE EXCEPTION 'Test 6e failed: unequip';
  END IF;
  IF public.shop_equip(u, 'profile_bg', 'bg_birch_grove') ->> 'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Test 6f failed'; END IF;

  -- 7. журнал = баланс: 100 − 60 − 30 = 10
  IF (SELECT sum(delta) FROM public.spores_ledger WHERE user_id = u) IS DISTINCT FROM 10 OR (SELECT spores FROM public.users WHERE id = u) IS DISTINCT FROM 10 THEN
    RAISE EXCEPTION 'Test 7 failed';
  END IF;
  RAISE NOTICE 'OK Лавка: купівля, повтор, нестача, сезон, гість, вибір';
END $$;

-- 8. товар вимкнули — куплене лишається й видно в Лавці; невикуплені вимкнені — ні
RESET ROLE;
UPDATE public.shop_items SET enabled = false WHERE id IN ('bg_birch_grove', 'bg_pine_forest');
SET LOCAL ROLE service_role;
DO $$
DECLARE
  u CONSTANT UUID := 'd9000001-0000-4000-8000-0000000097a1';
  r JSONB := public.my_shop('d9000001-0000-4000-8000-0000000097a1');
BEGIN
  IF (r ->> 'balance')::int IS DISTINCT FROM 10
     OR ((r -> 'items') @> '[{"id":"bg_birch_grove","owned":true,"equipped":true,"enabled":false}]') IS NOT TRUE
     OR ((r -> 'items') @> '[{"id":"bg_pine_forest"}]') IS DISTINCT FROM FALSE
     OR ((r -> 'items') @> '[{"id":"marker_red","owned":true,"equipped":true}]') IS NOT TRUE
     OR r -> 'items' -> 0 ->> 'kind' IS DISTINCT FROM 'profile_bg' THEN
    RAISE EXCEPTION 'Test 8a failed: %', r;
  END IF;
  IF public.shop_equip(u, 'profile_bg', 'bg_birch_grove') ->> 'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Test 8b failed'; END IF;
  RAISE NOTICE 'OK Лавка: куплене лишається';
END $$;

-- 9. клієнт — ні таблиць, ні функцій; service_role не змінює куплене напряму
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN PERFORM 1 FROM public.shop_items LIMIT 1; RAISE EXCEPTION 'Test 9a failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.shop_buy('d9000001-0000-4000-8000-0000000097a1', 'marker_blue'); RAISE EXCEPTION 'Test 9b failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.my_shop('d9000001-0000-4000-8000-0000000097a1'); RAISE EXCEPTION 'Test 9c failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$
BEGIN
  BEGIN INSERT INTO public.user_items (user_id, item_id, price) VALUES ('d9000001-0000-4000-8000-0000000097a1', 'marker_blue', 0);
    RAISE EXCEPTION 'Test 9d failed: service_role grants items';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.shop_items SET price = 1; RAISE EXCEPTION 'Test 9e failed: service_role changes prices';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RAISE NOTICE 'OK Лавка: доступ';
END $$;
RESET ROLE;

ROLLBACK;
