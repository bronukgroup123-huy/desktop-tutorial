-- ============================================================================
-- B9.6: картинки товарів є — товари в продаж (рішення PO 2026-12-03)
--  * Березова шафа — безкоштовна стандартна вітрина трофеїв для всіх (у застосунку), тому не товар.
--  * Соснова, темний дуб, кам'яна шафи й 8 фонів профілю — у продаж за «спори».
--  * Безкоштовні фони профілю — як і були (за рівнем), товарами не стають.
-- ============================================================================

-- березову ніхто не купував (усі товари були вимкнені) — прибираємо; на випадок, якщо хтось мав, лише вимикаємо
DELETE FROM public.shop_items s
WHERE s.id = 'shelf_birch' AND NOT EXISTS (SELECT 1 FROM public.user_items u WHERE u.item_id = s.id);
UPDATE public.shop_items SET enabled = false WHERE id = 'shelf_birch';

INSERT INTO public.shop_items (id, kind, title, price, position) VALUES
  ('shelf_oak', 'trophy_shelf', 'Темний дуб', 60, 5)
ON CONFLICT (id) DO NOTHING;

UPDATE public.shop_items SET enabled = true
WHERE id IN (
  'shelf_pine', 'shelf_oak', 'shelf_stone',
  'bg_birch_grove', 'bg_pine_forest', 'bg_misty_morning', 'bg_mushroom_meadow',
  'bg_fireflies', 'bg_autumn', 'bg_winter', 'bg_spring'
);
