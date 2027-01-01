-- B9.6 (міграція 20261203130000): березова шафа не продається; соснова, темний дуб, кам'яна й 8 фонів — у продажу;
-- значки точок (20261206100000) — 5 у продажу; листівки (20261211090000) — 3 у продажу.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.shop_items WHERE id = 'shelf_birch' AND enabled) THEN
    RAISE EXCEPTION 'FAIL shelf_birch is on sale (it is the free default)';
  END IF;
  IF (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'trophy_shelf') IS DISTINCT FROM 3
     OR (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'profile_bg') IS DISTINCT FROM 8
     OR (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'pick_marker') IS DISTINCT FROM 5
     OR (SELECT count(*) FROM public.shop_items WHERE enabled AND kind = 'share_card') IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION 'FAIL on sale: %', (SELECT string_agg(id, ',' ORDER BY id) FROM public.shop_items WHERE enabled);
  END IF;
  IF (SELECT title FROM public.shop_items WHERE id = 'shelf_oak') IS DISTINCT FROM 'Темний дуб' THEN RAISE EXCEPTION 'FAIL shelf_oak'; END IF;
  RAISE NOTICE 'OK товари з картинками — у продажу';
END $$;
