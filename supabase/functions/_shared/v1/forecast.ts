// ============================================================================
// POST v1-forecast — прогноз для точки з готовими підписами (Response Shaping)
// (BACKEND_PLAN B2.1)
//
// Body: { lat, lng, date: YYYY-MM-DD, forestType? }
// 200 { data: { regionName, date, forest, top1, alternative, warnings, noDataReason? } }
// 400 invalid_body · 401 · 403 outside_home_region / pro_required · 404 me_not_found ·
// 409 home_region_required / area_required · 422 (дата поза горизонтом) · 429 · 500
//
// Застосунок користується v1-analysis; ця функція лишилась для старих збірок і діє за тими самими
// обмеженнями: точка у своїй ділянці, дні Free / Pro, спільний добовий ліміт (`point-forecast.ts`).
//
// Заборона №1 (маніфест): жодних чисел-ймовірностей у відповіді — тільки рівні з
// готовими підписами й кольорами. RegionGuard — завжди, за Home Region з профілю.
// ============================================================================

import { z } from "npm:zod@3.25.76";
import type { ScoredSpecies, WeatherData } from "../forecast/types.ts";
import { fruitingWhenLabel, levelReasonLabel, limitLabels, waveBlock, whenLabel, whyLabels } from "./forecast-labels.ts";
import { HttpError } from "../http.ts";
import { IDENTIFY } from "./identify-data.ts";

/** «2026-13-45» і «2026-02-30» відповідають шаблону, але не є датами. */
export function isRealDate(s: string): boolean {
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
}

export const ForecastInputSchema = z.object({
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(isRealDate, "такої дати немає"),
  forestType: z.string().max(32).optional(),
});
export type ForecastBody = z.infer<typeof ForecastInputSchema>;

export type ProbabilityLevel = "no_data" | "low" | "medium" | "high" | "peak";

export const LEVEL_LABEL: Record<ProbabilityLevel, string> = {
  peak: "Пікова ймовірність",
  high: "Висока ймовірність",
  medium: "Середня ймовірність",
  low: "Низька ймовірність",
  no_data: "Недостатньо даних",
};

export const LEVEL_COLOR: Record<ProbabilityLevel, string> = {
  peak: "#10b981",
  high: "#22c55e",
  medium: "#eab308",
  low: "#f97316",
  no_data: "#94a3b8",
};

export function normalizeLevel(p: string): ProbabilityLevel {
  return (["peak", "high", "medium", "low", "no_data"] as const).includes(p as ProbabilityLevel)
    ? p as ProbabilityLevel
    : "no_data";
}

/** Вид у відповіді: тільки рівень і готові підписи — без score / probability. */
export function shapeSpecies(
  s: ScoredSpecies | null,
  weather: WeatherData | null | undefined = null,
  opts: { identify?: boolean } = {},
): Record<string, unknown> | null {
  if (!s) return null;
  const level = normalizeLevel(s.probability);
  const why = whyLabels(s.matched, weather);
  // Що знижує рівень — щоб «✓» у why_labels не суперечили бейджу (напр. «Низька»).
  const limits = level === "no_data" ? [] : limitLabels(s.missed, s.matched, level, weather, s.fruiting);
  return {
    mushroom_type: s.mushroom_type,
    name_ua: s.name_ua,
    level,
    level_label: LEVEL_LABEL[level],
    level_color: LEVEL_COLOR[level],
    when_label: fruitingWhenLabel(s.fruiting) ?? whenLabel(s.wave, weather),
    where_label: s.where ?? "У лісі, де ростуть дерева-симбіонти цього виду",
    why_labels: why,
    limit_labels: limits,
    // «Чому середня: хвиля тільки починається…» — одне речення над картою виду.
    reason_label: levelReasonLabel(level, limits, why, s.fruiting),
    // Смужка хвилі: день і стадії (підйом / розпал / спад), без чисел сили.
    wave: waveBlock(s.fruiting),
    // «Як відрізнити» — з довідника (scripts/catalog_sync/identify.py): ознаки, двійник, правило.
    // В аналізі ділянки — один раз на вид у result.identify (без дублювання по днях).
    ...(opts.identify === false ? {} : { identify: IDENTIFY[s.mushroom_type] ?? null }),
  };
}

export function parseForecastBody(body: unknown): ForecastBody {
  const r = ForecastInputSchema.safeParse(body);
  if (!r.success) {
    const issue = r.error.issues[0];
    throw new HttpError(
      400,
      "invalid_body",
      issue ? `${issue.path.join(".") || "body"}: ${issue.message}` : "Некоректне тіло запиту",
    );
  }
  return r.data;
}
