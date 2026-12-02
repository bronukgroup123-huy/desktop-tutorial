// ============================================================================
// Edge Function: v1-photo-cleanup — B3.0b, безпечний перший етап.
//
// Щоденний cron викликає handler-only server secret у `x-mr-server-key`.
// Функція працює ВИКЛЮЧНО як dry-run: сканує чернетки старші за 72 години,
// звіряє їх з mushroom_picks і записує лише агрегати. Нічого не видаляє.
// ============================================================================

import { handle, serverServiceKeys, serviceClient } from "../_shared/http.ts";
import { PICKS_BUCKET } from "../_shared/picks/image.ts";
import {
  handlePhotoCleanup,
  type PhotoCleanupSummary,
  type StorageListEntry,
} from "../_shared/v1/photo-cleanup.ts";

Deno.serve(handle((req) => {
  const serviceKeys = serverServiceKeys();
  const db = serviceClient(serviceKeys[0]);
  const bucket = db.storage.from(PICKS_BUCKET);

  return handlePhotoCleanup(req, {
    serviceKeys,
    list: async (prefix, options) => {
      const { data, error } = await bucket.list(prefix, options);
      return { data: data as StorageListEntry[] | null, error };
    },
    findReferenced: async (paths) => {
      const { data, error } = await db
        .from("mushroom_picks")
        .select("photo_url")
        .in("photo_url", paths);
      return {
        data: data?.map((row) =>
          row.photo_url
        ).filter((path): path is string => typeof path === "string") ?? null,
        error,
      };
    },
    record: async (summary: PhotoCleanupSummary) => {
      const { error } = await db.from("photo_cleanup_runs").insert(summary);
      return { error };
    },
  });
}));
