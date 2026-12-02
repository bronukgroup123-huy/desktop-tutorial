-- ============================================================================
-- B9.6b: «Лавка» — що купується за «спори» (ADR-021 §21.6.1; рішення PO 2026-12-02)
--
--  * shop_items — каталог: вид (фон профілю, поличка трофеїв, значок точок, листівка), назва, ціна,
--    сезон (місяці за Києвом; NULL — завжди). Ціни й наявність — конфіг без деплою.
--    Усе засіяне — enabled = false: продається, лише коли картинка є в застосунку (B9.6d/B9.6c).
--  * user_items — куплене (назавжди); user_equipped — один активний на вид (NULL — стандартний).
--  * Покупка — ланцюжок, як і нарахування (docs/REWARD_CHAINS.md): акаунт → товар є → у сезон →
--    ще не куплено → вистачає «спор» → одна транзакція: блокування рядка користувача, запис у журнал
--    (від'ємний, один на товар), куплене, вибрано.
--  * Нічого з переваг (точки, Pro, аватари рівнів, знання, безпека) не продається; «спори» не
--    передаються; за гроші не купуються.
-- ============================================================================

ALTER TABLE public.spores_ledger DROP CONSTRAINT IF EXISTS spores_ledger_reason_check;
ALTER TABLE public.spores_ledger ADD CONSTRAINT spores_ledger_reason_check
  CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke', 'shop'));

CREATE TABLE IF NOT EXISTS public.shop_items (
  id TEXT PRIMARY KEY CHECK (id ~ '^[a-z0-9_]{2,40}$'),
  kind TEXT NOT NULL CHECK (kind IN ('profile_bg', 'trophy_shelf', 'pick_marker', 'share_card')),
  title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 60),
  price INT NOT NULL CHECK (price BETWEEN 1 AND 1000),
  season_months SMALLINT[] CHECK (season_months IS NULL OR (cardinality(season_months) BETWEEN 1 AND 12
                                  AND season_months <@ ARRAY[1,2,3,4,5,6,7,8,9,10,11,12]::smallint[])),
  enabled BOOLEAN NOT NULL DEFAULT false,
  position INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT shop_items_id_kind UNIQUE (id, kind)
);

CREATE TABLE IF NOT EXISTS public.user_items (
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  item_id TEXT NOT NULL REFERENCES public.shop_items (id),
  price INT NOT NULL,
  bought_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, item_id)
);

CREATE TABLE IF NOT EXISTS public.user_equipped (
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  item_id TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, kind),
  -- вибрати можна лише своє й лише на свій вид
  FOREIGN KEY (user_id, item_id) REFERENCES public.user_items (user_id, item_id) ON DELETE CASCADE,
  FOREIGN KEY (item_id, kind) REFERENCES public.shop_items (id, kind)
);

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['shop_items', 'user_items', 'user_equipped'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated, service_role', t);
  END LOOP;
END $$;
GRANT SELECT ON public.shop_items, public.user_items, public.user_equipped TO service_role;

-- Перший каталог (ціни — діапазони §21.6.1). Вимкнено, доки немає картинок.
INSERT INTO public.shop_items (id, kind, title, price, season_months, position) VALUES
  ('bg_birch_grove',     'profile_bg',   'Березовий гай',         60,  NULL,                  10),
  ('bg_pine_forest',     'profile_bg',   'Сосновий бір',          60,  NULL,                  20),
  ('bg_misty_morning',   'profile_bg',   'Туманний ранок',        90,  NULL,                  30),
  ('bg_mushroom_meadow', 'profile_bg',   'Грибна галявина',       120, NULL,                  40),
  ('bg_fireflies',       'profile_bg',   'Нічні світлячки',       150, NULL,                  50),
  ('bg_autumn',          'profile_bg',   'Золота осінь',          100, ARRAY[9,10,11]::smallint[], 60),
  ('bg_winter',          'profile_bg',   'Зимовий ліс',           100, ARRAY[12,1,2]::smallint[],  70),
  ('bg_spring',          'profile_bg',   'Весняні зморшки',       100, ARRAY[3,4,5]::smallint[],   80),
  ('shelf_birch',        'trophy_shelf', 'Березова поличка',      60,  NULL,                  10),
  ('shelf_pine',         'trophy_shelf', 'Соснова поличка',       60,  NULL,                  20),
  ('shelf_stone',        'trophy_shelf', 'Кам''яна поличка',      60,  NULL,                  30),
  ('marker_red',         'pick_marker',  'Червоний гриб',         30,  NULL,                  10),
  ('marker_blue',        'pick_marker',  'Синій гриб',            30,  NULL,                  20),
  ('marker_porcini',     'pick_marker',  'Білий гриб',            50,  NULL,                  30),
  ('marker_chanterelle', 'pick_marker',  'Лисичка',               50,  NULL,                  40),
  ('marker_gold',        'pick_marker',  'Золотий гриб',          80,  NULL,                  50),
  ('card_forest',        'share_card',   'Лісова листівка',       40,  NULL,                  10),
  ('card_autumn',        'share_card',   'Осіння листівка',       40,  NULL,                  20),
  ('card_winter',        'share_card',   'Зимова листівка',       40,  NULL,                  30)
ON CONFLICT (id) DO NOTHING;

-- Купити: { ok, code?, balance, price }. Коди: registration_required, item_not_found,
-- out_of_season, already_owned, not_enough_spores.
CREATE OR REPLACE FUNCTION public.shop_buy(p_user_id UUID, p_item_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  it public.shop_items;
  v_balance INT;
  v_month INT := extract(month FROM now() AT TIME ZONE 'Europe/Kyiv')::int;
BEGIN
  -- 1) акаунт (гість не має «спор»)
  IF NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user_id AND NOT coalesce(a.is_anonymous, false)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'registration_required');
  END IF;
  -- покупки однієї людини — по черзі (баланс не піде в мінус від двох одночасних покупок)
  SELECT u.spores INTO v_balance FROM public.users u WHERE u.id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'registration_required'); END IF;
  -- 2) товар є й продається
  SELECT * INTO it FROM public.shop_items WHERE id = p_item_id AND enabled;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'item_not_found', 'balance', v_balance); END IF;
  -- 3) у сезон
  IF it.season_months IS NOT NULL AND NOT (v_month = ANY (it.season_months)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'out_of_season', 'balance', v_balance, 'price', it.price);
  END IF;
  -- 4) ще не куплено
  IF EXISTS (SELECT 1 FROM public.user_items ui WHERE ui.user_id = p_user_id AND ui.item_id = it.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'already_owned', 'balance', v_balance, 'price', it.price);
  END IF;
  -- 5) вистачає «спор»
  IF v_balance < it.price THEN
    RETURN jsonb_build_object('ok', false, 'code', 'not_enough_spores', 'balance', v_balance, 'price', it.price);
  END IF;
  -- 6) списати, видати, вибрати — разом
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES (p_user_id, -it.price, 'shop', it.id);
  INSERT INTO public.user_items (user_id, item_id, price) VALUES (p_user_id, it.id, it.price);
  INSERT INTO public.user_equipped (user_id, kind, item_id) VALUES (p_user_id, it.kind, it.id)
  ON CONFLICT (user_id, kind) DO UPDATE SET item_id = EXCLUDED.item_id, updated_at = now();
  SELECT u.spores INTO v_balance FROM public.users u WHERE u.id = p_user_id;
  RETURN jsonb_build_object('ok', true, 'balance', v_balance, 'price', it.price, 'kind', it.kind, 'item_id', it.id);
END;
$$;

-- Вибрати куплене (p_item_id NULL — стандартний вигляд). Коди: registration_required, invalid_kind, not_owned.
CREATE OR REPLACE FUNCTION public.shop_equip(p_user_id UUID, p_kind TEXT, p_item_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user_id AND NOT coalesce(a.is_anonymous, false)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'registration_required');
  END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('profile_bg', 'trophy_shelf', 'pick_marker', 'share_card') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'invalid_kind');
  END IF;
  IF p_item_id IS NULL THEN
    DELETE FROM public.user_equipped WHERE user_id = p_user_id AND kind = p_kind;
    RETURN jsonb_build_object('ok', true, 'kind', p_kind, 'item_id', NULL);
  END IF;
  -- куплене лишається вашим, навіть якщо його вже не продають або минув сезон
  IF NOT EXISTS (SELECT 1 FROM public.user_items ui JOIN public.shop_items s ON s.id = ui.item_id
                 WHERE ui.user_id = p_user_id AND ui.item_id = p_item_id AND s.kind = p_kind) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'not_owned');
  END IF;
  INSERT INTO public.user_equipped (user_id, kind, item_id) VALUES (p_user_id, p_kind, p_item_id)
  ON CONFLICT (user_id, kind) DO UPDATE SET item_id = EXCLUDED.item_id, updated_at = now();
  RETURN jsonb_build_object('ok', true, 'kind', p_kind, 'item_id', p_item_id);
END;
$$;

-- Лавка для екрана: баланс, товари (що продається + усе куплене), вибране.
CREATE OR REPLACE FUNCTION public.my_shop(p_user_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'balance', coalesce((SELECT u.spores FROM public.users u WHERE u.id = p_user_id), 0),
    'month', extract(month FROM now() AT TIME ZONE 'Europe/Kyiv')::int,
    'items', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'id', s.id, 'kind', s.kind, 'title', s.title, 'price', s.price, 'season_months', s.season_months,
               'enabled', s.enabled, 'owned', ui.item_id IS NOT NULL, 'equipped', ue.item_id IS NOT NULL)
             ORDER BY array_position(ARRAY['profile_bg', 'trophy_shelf', 'pick_marker', 'share_card'], s.kind), s.position, s.id)
      FROM public.shop_items s
      LEFT JOIN public.user_items ui ON ui.user_id = p_user_id AND ui.item_id = s.id
      LEFT JOIN public.user_equipped ue ON ue.user_id = p_user_id AND ue.item_id = s.id
      WHERE s.enabled OR ui.item_id IS NOT NULL
    ), '[]'::jsonb)
  );
$$;

DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY['shop_buy(uuid, text)', 'shop_equip(uuid, text, text)', 'my_shop(uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', f);
  END LOOP;
END $$;
