// ============================================================================
// Edge Function: v1-wave-alerts — щоденні сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19)
// POST /functions/v1/v1-wave-alerts — щоранку з розкладу бази (server key, робота у фоні) і запасним
// запуском GitHub Actions (короткоживучий OIDC token із точними claims репозиторію/workflow).
// Логіка — `_shared/v1/wave-alerts.ts`.
// ============================================================================

import { ForecastEngine } from "../_shared/forecast/engine.ts";
import { type FeatureFlags, loadFeatureFlags } from "../_shared/forecast/flags.ts";
import { fetchTerrain } from "../_shared/forecast/terrain.ts";
import type { ForecastInput } from "../_shared/forecast/types.ts";
import { sendPush } from "../_shared/guardian/notifications/firebase.ts";
import { verifyGitHubActionsOidc } from "../_shared/github-actions-oidc.ts";
import { handle, serverServiceKeys, serviceClient, supabaseTokenVerifier } from "../_shared/http.ts";
import { handleWaveAlerts } from "../_shared/v1/wave-alerts.ts";

import { proFeature } from "../_shared/v1/pro.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };

Deno.serve(handle((req) => {
  const serviceKeys = serverServiceKeys();
  const db = serviceClient(serviceKeys[0]);
  const audience = new URL("/functions/v1/v1-wave-alerts", Deno.env.get("SUPABASE_URL")!).toString();
  let flags: Promise<FeatureFlags> | null = null;

  return handleWaveAlerts(req, {
    db,
    verify: supabaseTokenVerifier,
    hasAnalysisPro: proFeature(db, "analysis_pro"),
    serviceKeys,
    verifyScheduleToken: (token) => verifyGitHubActionsOidc(token, audience),
    background: (work) => EdgeRuntime.waitUntil(work),
    allowAll: Deno.env.get("WAVE_ALERTS_FOR_ALL") === "true",
    terrain: (lat, lng, sizeKm) => fetchTerrain(lat, lng, sizeKm),
    forecast: async (input) => {
      flags ??= loadFeatureFlags(db as unknown as Parameters<typeof loadFeatureFlags>[0]);
      const engineInput: ForecastInput = {
        lat: input.lat,
        lng: input.lng,
        date: new Date(`${input.dates[0]}T00:00:00Z`),
        forestType: input.forestType as ForecastInput["forestType"],
        forestConfirmed: input.forestType !== null,
        homeRegionId: input.homeRegionId,
        terrain: input.terrain ?? null,
      };
      return ForecastEngine.forecastDays(
        engineInput,
        input.dates,
        db as unknown as Parameters<typeof ForecastEngine.forecastDays>[2],
        await flags,
      );
    },
    send: async (token, msg) => {
      const r = await sendPush({ token, title: msg.title, body: msg.body, data: msg.data, priority: "normal", tag: msg.tag });
      return {
        ok: r.success,
        unregistered: /registration-token-not-registered|not.?registered|invalid-registration/i.test(r.errorMessage ?? ""),
        disabled: r.errorMessage === "firebase_disabled",
      };
    },
  });
}));
