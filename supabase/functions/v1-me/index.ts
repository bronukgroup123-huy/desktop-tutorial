// ============================================================================
// Edge Function: v1-me (BACKEND_PLAN B1.3, B1.6, B1.9)
// GET   /functions/v1/v1-me
// PATCH /functions/v1/v1-me   { name?, home_region_slug?, accept_terms_version? }
//
// Профіль + is_guest + onboarding.next_step + region_change.allowed (ADR-001, ADR-016).
// Старий `me` (GDPR-експорт / видалення) лишається без змін до B6.1–B6.2.
// ============================================================================

import { handle, serviceClient, supabaseTokenVerifier } from "../_shared/http.ts";
import { PICKS_BUCKET } from "../_shared/picks/image.ts";
import { handleMe, type MeStorageEntry } from "../_shared/v1/me.ts";

Deno.serve(handle((req) => {
  const db = serviceClient();
  const bucket = db.storage.from(PICKS_BUCKET);
  return handleMe(req, {
    db,
    verify: supabaseTokenVerifier,
    photoStorage: {
      list: async (prefix, options) => {
        const { data, error } = await bucket.list(prefix, options);
        return { data: data as MeStorageEntry[] | null, error };
      },
      remove: async (paths) => {
        const { error } = await bucket.remove(paths);
        return { error };
      },
    },
  });
}));
