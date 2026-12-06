-- B9.6 (міграція 20261203130000): березова шафа не продається; соснова, темний дуб, кам'яна й 8 фонів — у продажу;
-- значки точок (20261206100000) — 5 у продажу; листівки — ще ні (немає картинок).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.shop_items WHERE id = 'shelf_birch' AND enabled) THEN
    RAISE EXCEPTION 'FAIL shelf_birch is on sale (it is the free default)';
  END IF;
  IF (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'trophy_shelf') <> 3
     OR (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'profile_bg') <> 8
     OR (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'pick_marker') <> 5
     OR EXISTS (SELECT 1 FROM public.shop_items WHERE enabled AND kind = 'share_card') THEN
    RAISE EXCEPTION 'FAIL on sale: %', (SELECT string_agg(id, ',' ORDER BY id) FROM public.shop_items WHERE enabled);
  END IF;
  IF (SELECT title FROM public.shop_items WHERE id = 'shelf_oak') <> 'Темний дуб' THEN RAISE EXCEPTION 'FAIL shelf_oak'; END IF;
  RAISE NOTICE 'OK товари з картинками — у продажу';
END $$;
