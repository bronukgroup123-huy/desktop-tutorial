// ============================================================================
// Forecast Engine — CrowdAdjuster (group 8.5, план v6.0 §11.6, FIX 2.12)
//
// Коригує ймовірнісний рівень за знахідками спільноти ПОРУЧ із ділянкою за 7 днів (crowd_counts):
//   підтверджені знахідки ЦЬОГО виду від ≥ 3 різних людей → +1 рівень
//   0–2                                   → без змін
// Люди прогноз лише підвищують: відсутність знахідок його не знижує — більшість лісів ніхто не відвідує, це не доказ
// відсутності грибів (як і «не знайшов», ADR-019 §19.9).
// Вище «peak» рівня немає.
// FIX 2.12: 'no_data' НЕ підвищується (early return).
// ============================================================================

import type { ScoredSpecies, ProbabilityLevel, ForecastContext } from "./types.ts";

/** Порядок рівнів БЕЗ 'no_data' — він early-return вище (FIX 2.12) */
const LEVEL_ORDER: ProbabilityLevel[] = ["low", "medium", "high", "peak"];

export function applyCrowdAdjust(
  s: ScoredSpecies,
  ctx: ForecastContext,
): ScoredSpecies {
  // FIX 2.12: no_data НЕ підвищується — жодних краудсорсингових зсувів
  if (s.probability === "no_data") return s;

  // різні автори за видом (crowd_counts); старі контексти без розбивки — загальна кількість
  const picks = ctx.crowd.verifiedBySpecies
    ? ctx.crowd.verifiedBySpecies[s.mushroom_type] ?? 0
    : ctx.crowd.verifiedPicks7d;
  if (picks < 3) return s;

  const idx = LEVEL_ORDER.indexOf(s.probability);
  const newLevel = LEVEL_ORDER[Math.min(LEVEL_ORDER.length - 1, idx + 1)];

  // Причини — у matched (реальне поле ScoredSpecies, 8.4a)
  const matched = [...s.matched, `Підтверджені знахідки цього виду поруч за тиждень — у ${picks} людей`];

  return { ...s, probability: newLevel, matched };
}
