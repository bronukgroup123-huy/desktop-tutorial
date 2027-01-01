-- ============================================================================
-- Прибирання фото: список файлів, місце зупинки, звіт (міграція 20270102100000)
--   * файла живої знахідки у списку немає; видаленої, чернетки й нічийний — є; чужих сховищ немає;
--   * кілька обмежених запусків проходять увесь список без пропусків і повторів, далі огляд починається знову;
--   * другий запуск поруч не стартує; перерваний лишає незавершений звіт, і наступний продовжує з місця зупинки;
--   * запізнілий запис закінченого запуску нічого не змінює; клієнтам усе це недоступне.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================
BEGIN;
UPDATE public.photo_cleanup_state SET run_id = NULL, leased_until = NULL, after_object = NULL, pass_started_at = NULL, pass_finished_at = NULL;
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

-- Підсумок запуску, як його надсилає функція.
CREATE FUNCTION pg_temp.summary(p_scanned INT) RETURNS JSONB LANGUAGE sql AS $$
  SELECT jsonb_build_object('scanned_objects', p_scanned, 'eligible_objects', 0, 'referenced_objects', 0,
    'candidate_objects', 0, 'candidate_bytes', 0, 'candidate_drafts', 0, 'candidate_pick_photos', 0, 'candidate_orphans', 0,
    'deleted_objects', 0, 'deleted_drafts', 0, 'deleted_pick_photos', 0, 'deleted_orphans', 0, 'deleted_bytes', 0,
    'skipped_live_reference', 0, 'failed_deletions', 0) $$;

SET LOCAL ROLE service_role;
DO $$
DECLARE names TEXT[]; sizes JSONB; page UUID[]; seen UUID[] := '{}'; listed UUID[]; r RECORD; n INT; runs INT := 0; first BIGINT;
BEGIN
  SELECT array_agg(o.name ORDER BY o.name COLLATE "C"), jsonb_agg(o.size ORDER BY o.name COLLATE "C") INTO names, sizes
  FROM public.photo_cleanup_objects(NULL, 1000) o WHERE o.name LIKE '%da000000-%';
  IF names IS DISTINCT FROM ARRAY[
    'da000000-0000-4000-8000-000000000001/da000000-0000-4000-8000-0000000000b1.jpg',
    'picks/da000000-0000-4000-8000-0000000000a2.jpg', 'picks/da000000-0000-4000-8000-0000000000a3.jpg']
    OR sizes IS DISTINCT FROM '[30, 20, null]'::jsonb THEN RAISE EXCEPTION 'Test 1 failed: % %', names, sizes; END IF;
  IF EXISTS (SELECT 1 FROM public.photo_cleanup_objects(NULL, NULL)) OR EXISTS (SELECT 1 FROM public.photo_cleanup_objects(NULL, -5)) THEN
    RAISE EXCEPTION 'Test 2 failed: no limit must mean nothing';
  END IF;

  -- по одному файлу за запуск, доки не дійдемо до кінця
  SELECT array_agg(o.id) INTO listed FROM public.photo_cleanup_objects(NULL, 1000) o;
  LOOP
    SELECT * INTO STRICT r FROM public.photo_cleanup_begin('dry_run', now());
    runs := runs + 1;
    SELECT array_agg(o.id) INTO page FROM public.photo_cleanup_objects(r.after_object, 1) o;
    IF page IS NULL THEN
      IF public.photo_cleanup_save(r.run_id, r.after_object, pg_temp.summary(0), 'end') IS NOT TRUE THEN RAISE EXCEPTION 'Test 3 failed: end'; END IF;
      EXIT;
    END IF;
    seen := seen || page;
    IF public.photo_cleanup_save(r.run_id, page[1], pg_temp.summary(1), 'objects') IS NOT TRUE THEN RAISE EXCEPTION 'Test 3 failed: save'; END IF;
  END LOOP;
  IF seen IS DISTINCT FROM listed OR runs IS DISTINCT FROM cardinality(listed) + 1 THEN RAISE EXCEPTION 'Test 3 failed: % runs saw %, listed %', runs, seen, listed; END IF;
  SELECT count(*) INTO n FROM public.photo_cleanup_state s WHERE s.after_object IS NULL AND s.leased_until IS NULL AND s.pass_finished_at = now() AND s.pass_started_at = now();
  IF n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 4 failed: the full pass is not recorded'; END IF;

  -- наступний огляд — від початку; поруч другий не стартує
  SELECT * INTO STRICT r FROM public.photo_cleanup_begin('dry_run', now());
  first := r.run_id;
  IF r.after_object IS NOT NULL THEN RAISE EXCEPTION 'Test 5 failed: the next pass does not start over'; END IF;
  IF EXISTS (SELECT 1 FROM public.photo_cleanup_begin('dry_run', now())) THEN RAISE EXCEPTION 'Test 5 failed: two runs at once'; END IF;
  IF public.photo_cleanup_save(first, listed[2], pg_temp.summary(2), NULL) IS NOT TRUE THEN RAISE EXCEPTION 'Test 6 failed: page'; END IF;
  IF (SELECT (x.scanned_objects, x.truncated, x.stopped_by, x.resumed) IS NOT DISTINCT FROM (2, true, NULL::text, false)
      FROM public.photo_cleanup_runs x WHERE x.id = first) IS NOT TRUE THEN RAISE EXCEPTION 'Test 6 failed: an unfinished run must look unfinished'; END IF;
END $$;
RESET ROLE;

-- запуск обірвано: за 3 хвилини місце вільне
UPDATE public.photo_cleanup_state SET leased_until = now() - interval '1 second';
SET LOCAL ROLE service_role;
DO $$
DECLARE r RECORD; old BIGINT; here UUID;
BEGIN
  SELECT s.run_id, s.after_object INTO old, here FROM public.photo_cleanup_state s;
  SELECT * INTO STRICT r FROM public.photo_cleanup_begin('dry_run', now());
  IF here IS NULL OR r.after_object IS DISTINCT FROM here THEN RAISE EXCEPTION 'Test 7 failed: work of the interrupted run is lost'; END IF;
  IF public.photo_cleanup_save(old, NULL, pg_temp.summary(9), 'end') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 8 failed: a stale run was accepted'; END IF;
  IF public.photo_cleanup_save(r.run_id, here, pg_temp.summary(3), 'error') IS NOT TRUE THEN RAISE EXCEPTION 'Test 9 failed'; END IF;
  -- відповідь загубилась: повтор того самого завершення — успіх, іншого — ні
  IF public.photo_cleanup_save(r.run_id, NULL, pg_temp.summary(8), 'error') IS NOT TRUE
    OR public.photo_cleanup_save(r.run_id, NULL, pg_temp.summary(8), 'end') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 9 failed: repeated finish'; END IF;
  -- запізніла сторінка вже закінченого запуску
  IF public.photo_cleanup_save(r.run_id, NULL, pg_temp.summary(1), NULL) IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 9 failed: a late page was accepted'; END IF;
  IF (SELECT (x.scanned_objects, x.truncated, x.stopped_by, x.resumed) IS NOT DISTINCT FROM (3, true, 'error', true)
      FROM public.photo_cleanup_runs x WHERE x.id = r.run_id) IS NOT TRUE
    OR (SELECT s.after_object IS NOT DISTINCT FROM here AND s.leased_until IS NULL FROM public.photo_cleanup_state s) IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 9 failed: report or place';
  END IF;
  -- неповний підсумок не проходить і нічого не змінює
  SELECT * INTO STRICT r FROM public.photo_cleanup_begin('dry_run', now());
  BEGIN
    PERFORM public.photo_cleanup_save(r.run_id, NULL, '{}', 'end');
    RAISE EXCEPTION 'Test 10 failed: an empty report was accepted';
  EXCEPTION WHEN not_null_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.photo_cleanup_state SET after_object = NULL;
    RAISE EXCEPTION 'Test 11 failed: service_role changes the place directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
RESET ROLE;

DO $$
DECLARE r TEXT; f TEXT;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH f IN ARRAY ARRAY['photo_cleanup_objects(uuid,integer)', 'photo_cleanup_begin(text,timestamptz)', 'photo_cleanup_save(bigint,uuid,jsonb,text)'] LOOP
      IF has_function_privilege(r, 'public.' || f, 'EXECUTE') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 12 failed: % %', r, f; END IF;
    END LOOP;
    IF has_table_privilege(r, 'public.photo_cleanup_state', 'SELECT') IS DISTINCT FROM false THEN RAISE EXCEPTION 'Test 12 failed: % state', r; END IF;
  END LOOP;
  IF (SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid = 'public.photo_cleanup_state'::regclass) IS NOT TRUE THEN RAISE EXCEPTION 'Test 13 failed: RLS'; END IF;
  RAISE NOTICE 'photo_cleanup_objects: OK';
END $$;
ROLLBACK;
