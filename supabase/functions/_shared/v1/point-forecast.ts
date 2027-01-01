// Обробник POST v1-forecast (логіка; мережеві залежності — у `v1-forecast/index.ts`). Доступ — спільний
// з аналізом ділянки (`takePointForecast`), щоб старий маршрут не обходив днів Pro й добового ліміту.
import { logProviderFailure } from "../log-safe.ts";
import type { ForecastInput, ForecastResult } from "../forecast/types.ts";
import { assertMethod, HttpError, ok, readJson, requireLimitedUser, type TokenVerifier } from "../http.ts";
import { type AnalysisDb, assertWeather, takePointForecast } from "./analysis.ts";
import { parseForecastBody, shapeSpecies } from "./forecast.ts";
import { forestLabel, weatherBlock } from "./forecast-labels.ts";

export interface PointForecastDeps {
  db: AnalysisDb;
  verify: TokenVerifier;
  forecast: (input: ForecastInput) => Promise<ForecastResult>;
  /** Pro (entitlements, B6.3). До запуску Pro — немає ні в кого. */
  hasAnalysisPro?: (userId: string) => Promise<boolean>;
  now?: () => Date;
}

export async function handlePointForecast(req: Request, deps: PointForecastDeps): Promise<Response> {
  assertMethod(req, ["POST"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-forecast");
  const body = parseForecastBody(await readJson(req));
  const access = await takePointForecast(deps, user, body, deps.now ? deps.now() : new Date());

  const input: ForecastInput = {
    lat: body.lat,
    lng: body.lng,
    date: new Date(body.date + "T00:00:00Z"),
    forestType: (body.forestType ?? null) as ForecastInput["forestType"],
    forestConfirmed: body.forestType !== undefined && body.forestType !== "",
    homeRegionId: access.regionId,
  };
  let result: ForecastResult;
  try {
    result = await deps.forecast(input);
    assertWeather([result]);
  } catch (err) {
    await access.refund();
    if (err instanceof HttpError) throw err;
    logProviderFailure("error", "[v1-forecast] forecast failed:", err);
    throw new HttpError(500, "internal_error", "Не вдалося порахувати прогноз. Спробуйте пізніше.");
  }

  const data: Record<string, unknown> = {
    regionName: result.regionName,
    date: result.date,
    forest: result.forest,
    forest_label: forestLabel(input.forestType, null),
    top1: shapeSpecies(result.top1, result.weather),
    alternative: shapeSpecies(result.alternative, result.weather),
    weather: weatherBlock(result.weather),
    warnings: result.warnings,
  };
  if (result.noDataReason) data.noDataReason = result.noDataReason;
  await access.finish();
  return ok(data, req);
}
