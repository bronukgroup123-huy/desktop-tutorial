-- ============================================================================
-- Список файлів для прибирання фото (міграція 20270102100000)
--   * файла живої знахідки у списку немає; видаленої, чернетки й нічийний — є; чужих сховищ немає;
--   * сторінки йдуть за назвою без пропусків і повторів; клієнтам функція недоступна.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================
BEGIN;
INSERT INTO auth.users (id, email) VALUES ('da000000-0000-4000-8000-000000000001', 'cleanup@test.local');
INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, pick_type, photo_url, deleted_at)
SELECT v.id::uuid, 'da000000-0000-4000-8000-000000000001', 'SRID=4326;POINT(24 49.8)', 'boletus_edulis', 'private',
       v.photo, v.gone
FROM (VALUES
  ('da000000-0000-4000-8000-0000000000a1', 'picks/da000000-0000-4000-8000-0000000000a1.jpg', NULL::timestamptz),
  ('da000000-0000-4000-8000-0000000000a2', 'picks/da000000-0000-4000-8000-0000000000a2.jpg', now() - interval '40 days')) AS v(id, photo, gone);
INSERT INTO storage.objects (bucket_id, name, metadata) VALUES
  ('mushroom-photos', 'picks/da000000-0000-4000-8000-0000000000a1.jpg', '{"size": 10}'),
  ('mushroom-photos', 'picks/da000000-0000-4000-8000-0000000000a2.jpg', '{"size": 20}'),
  ('mushroom-photos', 'picks/da000000-0000-4000-8000-0000000000a3.jpg', NULL),
  ('mushroom-photos', 'da000000-0000-4000-8000-000000000001/da000000-0000-4000-8000-0000000000b1.jpg', '{"size": 30}'),
  ('mushroom-catalog-photos', 'picks/da000000-0000-4000-8000-0000000000a4.jpg', '{"size": 40}');

SET LOCAL ROLE service_role;
DO $$
DECLARE names TEXT[]; page TEXT[]; after TEXT := ''; sizes JSONB;
BEGIN
  SELECT array_agg(o.name), jsonb_agg(o.size) INTO names, sizes FROM public.photo_cleanup_objects(NULL, 1000) o WHERE o.name LIKE '%da000000-%';
  IF names IS DISTINCT FROM ARRAY[
    'da000000-0000-4000-8000-000000000001/da000000-0000-4000-8000-0000000000b1.jpg',
    'picks/da000000-0000-4000-8000-0000000000a2.jpg', 'picks/da000000-0000-4000-8000-0000000000a3.jpg']
    OR sizes IS DISTINCT FROM '[30, 20, null]'::jsonb THEN RAISE EXCEPTION 'Test 1 failed: % %', names, sizes; END IF;

  names := '{}';
  LOOP
    SELECT array_agg(o.name) INTO page FROM public.photo_cleanup_objects(after, 1) o;
    EXIT WHEN page IS NULL;
    names := names || page; after := page[1];
  END LOOP;
  SELECT array_agg(o.name) INTO page FROM public.photo_cleanup_objects('', 1000) o;
  IF names IS DISTINCT FROM page THEN RAISE EXCEPTION 'Test 2 failed: pages % differ from the list %', names, page; END IF;
  IF EXISTS (SELECT 1 FROM public.photo_cleanup_objects('', NULL)) OR EXISTS (SELECT 1 FROM public.photo_cleanup_objects('', -5)) THEN
    RAISE EXCEPTION 'Test 3 failed: no limit must mean nothing';
  END IF;
END $$;
RESET ROLE;

DO $$
DECLARE r TEXT;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF has_function_privilege(r, 'public.photo_cleanup_objects(text,integer)', 'EXECUTE') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 4 failed: %', r; END IF;
  END LOOP;
  RAISE NOTICE 'photo_cleanup_objects: OK';
END $$;
ROLLBACK;
