// ============================================================================
// Edge Function: v1-forecast (BACKEND_PLAN B2.1)
// POST /functions/v1/v1-forecast   Body: { lat, lng, date (YYYY-MM-DD), forestType? }
//
// JWT обов'язковий (гість має JWT — ADR-001). Прогноз лише для точки у своїй ділянці; дні та добовий
// ліміт — як у v1-analysis. Відповідь без числових ймовірностей (маніфест, Заборона №1).
// Логіка — `_shared/v1/point-forecast.ts`.
// ============================================================================

import { ForecastEngine } from "../_shared/forecast/engine.ts";
import { loadFeatureFlags } from "../_shared/forecast/flags.ts";
import { handle, serviceClient, supabaseTokenVerifier } from "../_shared/http.ts";
import { handlePointForecast } from "../_shared/v1/point-forecast.ts";

import { proFeature } from "../_shared/v1/pro.ts";

Deno.serve(handle((req) => {
  const db = serviceClient();
  return handlePointForecast(req, {
    db,
    verify: supabaseTokenVerifier,
    hasAnalysisPro: proFeature(db, "analysis_pro"),
    forecast: async (input) =>
      await ForecastEngine.forecast(
        input,
        db as unknown as Parameters<typeof ForecastEngine.forecast>[1],
        await loadFeatureFlags(db as unknown as Parameters<typeof loadFeatureFlags>[0]),
      ),
  });
}));
