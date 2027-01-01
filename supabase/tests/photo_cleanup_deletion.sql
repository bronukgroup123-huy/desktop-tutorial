-- ============================================================================
-- B3.0b stage 2: delete remains off by default; config/report are service-only.
-- ============================================================================

BEGIN;

DO $$
DECLARE
  command_text TEXT;
  missing_columns INTEGER;
BEGIN
  IF (SELECT relrowsecurity AND relforcerowsecurity
          FROM pg_class WHERE oid = 'public.photo_cleanup_config'::regclass) IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL photo_cleanup_config без ENABLE/FORCE RLS';
  END IF;

  IF (SELECT mode FROM public.photo_cleanup_config WHERE singleton) IS DISTINCT FROM 'dry_run'
     OR (SELECT draft_grace_hours FROM public.photo_cleanup_config WHERE singleton) IS DISTINCT FROM 72
     OR (SELECT deleted_pick_grace_days FROM public.photo_cleanup_config WHERE singleton) IS DISTINCT FROM 30
     OR (SELECT max_deletions_per_run FROM public.photo_cleanup_config WHERE singleton) IS DISTINCT FROM 500 THEN
    RAISE EXCEPTION 'FAIL небезпечний або неправильний default cleanup config';
  END IF;

  IF has_table_privilege('anon', 'public.photo_cleanup_config', 'SELECT') IS DISTINCT FROM FALSE
     OR has_table_privilege('authenticated', 'public.photo_cleanup_config', 'SELECT') IS DISTINCT FROM FALSE
     OR has_table_privilege('service_role', 'public.photo_cleanup_config', 'UPDATE') IS DISTINCT FROM FALSE
     OR has_table_privilege('service_role', 'public.photo_cleanup_config', 'SELECT') IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL cleanup config має зайві або недостатні права';
  END IF;

  IF has_function_privilege('anon', 'public.photo_cleanup_existing_users(uuid[])', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('authenticated', 'public.photo_cleanup_existing_users(uuid[])', 'EXECUTE') IS DISTINCT FROM FALSE
     OR has_function_privilege('service_role', 'public.photo_cleanup_existing_users(uuid[])', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL helper існування Auth-користувачів має неправильні права';
  END IF;

  SELECT count(*) INTO missing_columns
  FROM unnest(ARRAY[
    'candidate_drafts', 'candidate_pick_photos', 'candidate_orphans',
    'deleted_drafts', 'deleted_pick_photos', 'deleted_orphans',
    'deleted_bytes', 'skipped_live_reference', 'failed_deletions'
  ]) AS expected(column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema = 'public'
      AND c.table_name = 'photo_cleanup_runs'
      AND c.column_name = expected.column_name
  );
  IF missing_columns IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'FAIL бракує колонок агрегованого звіту';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'photo_cleanup_runs'
      AND column_name IN ('path', 'object_path', 'user_id', 'pick_id')
  ) THEN
    RAISE EXCEPTION 'FAIL звіт не повинен зберігати шлях або id';
  END IF;

  SELECT command INTO command_text FROM cron.job WHERE jobname = 'photo-cleanup';
  IF command_text IS NULL OR position('x-mr-server-key' IN command_text) = 0 THEN
    RAISE EXCEPTION 'FAIL cleanup cron не створено або немає handler-only ключа';
  END IF;
  IF command_text ~* '(DELETE[[:space:]]+FROM|storage[.]objects|"mode"[[:space:]]*:[[:space:]]*"delete")' THEN
    RAISE EXCEPTION 'FAIL cron самостійно вмикає або виконує видалення';
  END IF;

  RAISE NOTICE 'OK B3.0b config dry_run, service-only access, aggregate report';
END $$;

SET LOCAL ROLE service_role;
INSERT INTO public.photo_cleanup_runs (
  mode, cutoff_at, scanned_objects, eligible_objects, referenced_objects,
  candidate_objects, candidate_bytes, candidate_drafts,
  candidate_pick_photos, candidate_orphans, deleted_objects,
  deleted_drafts, deleted_pick_photos, deleted_orphans, deleted_bytes,
  skipped_live_reference, failed_deletions, truncated
) VALUES (
  'delete', now() - interval '72 hours', 20, 8, 2,
  6, 4096, 2, 1, 3, 4, 1, 1, 2, 3072, 1, 1, true
);
DO $$
BEGIN
  IF (SELECT mode FROM public.photo_cleanup_runs ORDER BY id DESC LIMIT 1) IS DISTINCT FROM 'delete' THEN
    RAISE EXCEPTION 'FAIL service_role не може записати delete aggregate';
  END IF;
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM count(*) FROM public.photo_cleanup_config;
    RAISE EXCEPTION 'FAIL authenticated читає cleanup config';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.photo_cleanup_existing_users(ARRAY[]::UUID[]);
    RAISE EXCEPTION 'FAIL authenticated викликає cleanup auth helper';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
RESET ROLE;

ROLLBACK;
