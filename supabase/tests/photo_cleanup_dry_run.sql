-- ============================================================================
-- B3.0b: журнал dry-run закритий від API-ролей, а cron може лише рахувати.
-- ============================================================================

BEGIN;

DO $$
DECLARE
  command_text TEXT;
BEGIN
  IF (SELECT relrowsecurity AND relforcerowsecurity
          FROM pg_class WHERE oid = 'public.photo_cleanup_runs'::regclass) IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL photo_cleanup_runs без ENABLE/FORCE RLS';
  END IF;

  IF has_table_privilege('anon', 'public.photo_cleanup_runs', 'SELECT') IS DISTINCT FROM FALSE
     OR has_table_privilege('authenticated', 'public.photo_cleanup_runs', 'SELECT') IS DISTINCT FROM FALSE
     OR has_table_privilege('authenticated', 'public.photo_cleanup_runs', 'INSERT') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'FAIL журнал dry-run доступний клієнту';
  END IF;

  IF has_table_privilege('service_role', 'public.photo_cleanup_runs', 'SELECT, INSERT') IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL service_role не може записати dry-run';
  END IF;

  SELECT command INTO command_text FROM cron.job WHERE jobname = 'photo-cleanup';
  IF command_text IS NULL THEN
    RAISE EXCEPTION 'FAIL cron photo-cleanup не створено';
  END IF;
  IF position('x-mr-server-key' IN command_text) = 0 THEN
    RAISE EXCEPTION 'FAIL cron не передає handler-only ключ';
  END IF;
  IF command_text ~* '(DELETE[[:space:]]+FROM|storage[.]objects|/remove)' THEN
    RAISE EXCEPTION 'FAIL dry-run cron містить операцію видалення';
  END IF;
  RAISE NOTICE 'OK B3.0b cron — dry-run без видалення';
END $$;

SET LOCAL ROLE service_role;
INSERT INTO public.photo_cleanup_runs (
  mode, cutoff_at, scanned_objects, eligible_objects, referenced_objects,
  candidate_objects, candidate_bytes, deleted_objects, truncated
) VALUES ('dry_run', now() - interval '72 hours', 10, 4, 1, 3, 12345, 0, false);
DO $$
BEGIN
  IF (SELECT candidate_objects FROM public.photo_cleanup_runs ORDER BY id DESC LIMIT 1) IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION 'FAIL service_role не читає свій агрегований результат';
  END IF;
  RAISE NOTICE 'OK service_role записує лише агрегати';
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM count(*) FROM public.photo_cleanup_runs;
    RAISE EXCEPTION 'FAIL authenticated читає журнал';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE 'OK API-ролі не читають журнал';
END $$;
RESET ROLE;

ROLLBACK;
