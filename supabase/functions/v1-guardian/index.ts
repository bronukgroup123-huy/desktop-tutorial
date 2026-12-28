// ============================================================================
// Edge Function: v1-guardian — Наглядач у застосунку (ADR-022; BACKEND_PLAN B4.4–B4.11)
// GET / POST /functions/v1/v1-guardian — логіка в `_shared/v1/guardian.ts`.
// ============================================================================

import { handle, serviceClient, supabaseTokenVerifier } from "../_shared/http.ts";
import { handleGuardian } from "../_shared/v1/guardian.ts";
import { sendGuardianPush, sendTelegram, TELEGRAM_BOT } from "../_shared/v1/guardian-io.ts";

import { proFeature } from "../_shared/v1/pro.ts";

Deno.serve(handle((req) => {
  const db = serviceClient();
  return handleGuardian(req, {
    db,
    verify: supabaseTokenVerifier,
    send: sendGuardianPush,
    telegram: TELEGRAM_BOT ? sendTelegram : undefined,
    telegramBot: TELEGRAM_BOT,
    hasGuardians3: proFeature(db, "guardians_3"),
  });
}));
