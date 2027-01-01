// ============================================================================
// Edge Function: v1-photo-cleanup — B3.0b, контрольоване очищення фото.
//
// Щоденний cron викликає handler-only server secret у `x-mr-server-key`.
// Розклад просить роботу у фоні (`x-mr-background`): відповідь 202 одразу, звіт — у `photo_cleanup_runs`.
// Режим/пороги читаються з `photo_cleanup_config`; HTTP body не може увімкнути
// видалення. За замовчуванням і після міграції mode = dry_run.
// ============================================================================

import { handle, serverServiceKeys, serviceClient } from "../_shared/http.ts";
import { PICKS_BUCKET } from "../_shared/picks/image.ts";
import {
  CLEANUP_STEP_MS,
  handlePhotoCleanup,
  type PhotoCleanupConfig,
  type PickPhotoRow,
  type StorageListEntry,
} from "../_shared/v1/photo-cleanup.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };

Deno.serve(handle((req) => {
  const serviceKeys = serverServiceKeys();
  const db = serviceClient(serviceKeys[0], CLEANUP_STEP_MS);
  const bucket = db.storage.from(PICKS_BUCKET);

  return handlePhotoCleanup(req, {
    serviceKeys,
    background: (work) => EdgeRuntime.waitUntil(work),
    loadConfig: async () => {
      const { data, error } = await db
        .from("photo_cleanup_config")
        .select("mode, draft_grace_hours, deleted_pick_grace_days, max_deletions_per_run")
        .eq("singleton", true)
        .single();
      return { data: data as PhotoCleanupConfig | null, error };
    },
    begin: async (mode, cutoffAt) => {
      const { data, error } = await db
        .rpc("photo_cleanup_begin", { p_mode: mode, p_cutoff: cutoffAt })
        .maybeSingle();
      return { data: data as { run_id: number; after_object: string | null } | null, error };
    },
    save: async (run, after, counts, stoppedBy) => {
      const { data, error } = await db.rpc("photo_cleanup_save", {
        p_run: run,
        p_after: after,
        p_summary: counts,
        p_stopped_by: stoppedBy,
      });
      return { data: data as boolean | null, error };
    },
    list: async (after, limit) => {
      const { data, error } = await db.rpc("photo_cleanup_objects", { p_after: after, p_limit: limit });
      return { data: data as StorageListEntry[] | null, error };
    },
    findByPhotoPaths: async (paths) => {
      const { data, error } = await db
        .from("mushroom_picks")
        .select("id, photo_url, deleted_at")
        .in("photo_url", paths);
      return { data: data as PickPhotoRow[] | null, error };
    },
    findByPickIds: async (ids) => {
      const { data, error } = await db
        .from("mushroom_picks")
        .select("id, photo_url, deleted_at")
        .in("id", ids);
      return { data: data as PickPhotoRow[] | null, error };
    },
    findExistingUsers: async (ids) => {
      const { data, error } = await db.rpc("photo_cleanup_existing_users", {
        p_user_ids: ids,
      });
      return {
        data: (data as Array<{ user_id?: unknown }> | null)?.flatMap((row) =>
          typeof row.user_id === "string" ? [row.user_id] : []
        ) ?? null,
        error,
      };
    },
    hasLiveReference: async (path) => {
      const { data, error } = await db
        .from("mushroom_picks")
        .select("id")
        .eq("photo_url", path)
        .is("deleted_at", null)
        .limit(1);
      return { data: error ? null : (data?.length ?? 0) > 0, error };
    },
    remove: async (paths) => {
      const { error } = await bucket.remove(paths);
      return { error };
    },
  });
}));
