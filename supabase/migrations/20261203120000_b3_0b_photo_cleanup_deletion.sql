-- ============================================================================
-- B3.0b stage 2 — server-controlled photo cleanup, disabled by default.
--
-- The migration only adds configuration/reporting and points cron at the same
-- Edge Function. `mode = dry_run` is inserted explicitly; no Storage object is
-- deleted by SQL and enabling delete remains a separate owner action.
-- ============================================================================

CREATE TABLE public.photo_cleanup_config (
  singleton BOOLEAN PRIMARY KEY DEFAULT true CHECK (singleton),
  mode TEXT NOT NULL DEFAULT 'dry_run' CHECK (mode IN ('dry_run', 'delete')),
  draft_grace_hours INTEGER NOT NULL DEFAULT 72
    CHECK (draft_grace_hours BETWEEN 1 AND 720),
  deleted_pick_grace_days INTEGER NOT NULL DEFAULT 30
    CHECK (deleted_pick_grace_days BETWEEN 1 AND 3650),
  max_deletions_per_run INTEGER NOT NULL DEFAULT 500
    CHECK (max_deletions_per_run BETWEEN 1 AND 500),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.photo_cleanup_config (
  singleton, mode, draft_grace_hours, deleted_pick_grace_days,
  max_deletions_per_run
) VALUES (true, 'dry_run', 72, 30, 500);

COMMENT ON TABLE public.photo_cleanup_config IS
  'B3.0b singleton server config. Delete is disabled by default and enabled only by an owner SQL decision.';

ALTER TABLE public.photo_cleanup_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.photo_cleanup_config FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.photo_cleanup_config FROM PUBLIC, anon, authenticated;
-- Supabase's default grants can give service_role broader table privileges;
-- keep runtime access read-only so the Edge Function itself cannot toggle mode.
REVOKE ALL ON TABLE public.photo_cleanup_config FROM service_role;
GRANT SELECT ON TABLE public.photo_cleanup_config TO service_role;

-- Batched existence check for Auth owners. auth.users is intentionally not
-- exposed by the Data API; this narrow helper returns only ids supplied by the
-- trusted cleanup function and remains unavailable to client roles.
CREATE OR REPLACE FUNCTION public.photo_cleanup_existing_users(p_user_ids UUID[])
RETURNS TABLE(user_id UUID)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT u.id
  FROM auth.users AS u
  WHERE u.id = ANY(COALESCE(p_user_ids, ARRAY[]::UUID[]));
$$;

REVOKE ALL ON FUNCTION public.photo_cleanup_existing_users(UUID[])
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.photo_cleanup_existing_users(UUID[])
  TO service_role;

ALTER TABLE public.photo_cleanup_runs
  DROP CONSTRAINT IF EXISTS photo_cleanup_runs_mode_check,
  DROP CONSTRAINT IF EXISTS photo_cleanup_runs_deleted_objects_check;

ALTER TABLE public.photo_cleanup_runs
  ALTER COLUMN mode SET DEFAULT 'dry_run',
  ADD CONSTRAINT photo_cleanup_runs_mode_check
    CHECK (mode IN ('dry_run', 'delete')),
  ADD CONSTRAINT photo_cleanup_runs_deleted_objects_check
    CHECK (deleted_objects >= 0),
  ADD COLUMN candidate_drafts INTEGER NOT NULL DEFAULT 0
    CHECK (candidate_drafts >= 0),
  ADD COLUMN candidate_pick_photos INTEGER NOT NULL DEFAULT 0
    CHECK (candidate_pick_photos >= 0),
  ADD COLUMN candidate_orphans INTEGER NOT NULL DEFAULT 0
    CHECK (candidate_orphans >= 0),
  ADD COLUMN deleted_drafts INTEGER NOT NULL DEFAULT 0
    CHECK (deleted_drafts >= 0),
  ADD COLUMN deleted_pick_photos INTEGER NOT NULL DEFAULT 0
    CHECK (deleted_pick_photos >= 0),
  ADD COLUMN deleted_orphans INTEGER NOT NULL DEFAULT 0
    CHECK (deleted_orphans >= 0),
  ADD COLUMN deleted_bytes BIGINT NOT NULL DEFAULT 0
    CHECK (deleted_bytes >= 0),
  ADD COLUMN skipped_live_reference INTEGER NOT NULL DEFAULT 0
    CHECK (skipped_live_reference >= 0),
  ADD COLUMN failed_deletions INTEGER NOT NULL DEFAULT 0
    CHECK (failed_deletions >= 0),
  ADD CONSTRAINT photo_cleanup_runs_deleted_kinds_check CHECK (
    deleted_objects = deleted_drafts + deleted_pick_photos + deleted_orphans
  );

COMMENT ON TABLE public.photo_cleanup_runs IS
  'B3.0b aggregate-only cleanup report. Never stores object paths or user ids.';

-- Replace the stage-1-named schedule. The request cannot select a mode; the
-- handler reads the singleton config on every run.
DO $do$
DECLARE
  existing_job BIGINT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    RETURN;
  END IF;

  FOR existing_job IN
    SELECT jobid FROM cron.job
    WHERE jobname IN ('photo-cleanup-dry-run', 'photo-cleanup')
  LOOP
    PERFORM cron.unschedule(existing_job);
  END LOOP;

  PERFORM cron.schedule(
    'photo-cleanup',
    '17 3 * * *',
    $job$
      SELECT net.http_post(
        url := cfg.url || '/functions/v1/v1-photo-cleanup',
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'x-mr-server-key', cfg.service_key
        ),
        body := '{}'::jsonb,
        timeout_milliseconds := 50000
      )
      FROM public.guardian_fn_config() AS cfg
      WHERE cfg.url IS NOT NULL AND cfg.service_key IS NOT NULL;
    $job$
  );
END;
$do$;
