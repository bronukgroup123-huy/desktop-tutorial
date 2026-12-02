// ============================================================================
// B9.6a: «спори» — екран балансу (ADR-021 §21.6, §21.6.1)
//
// GET v1-me?spores=1 → { data: { balance, balance_label, history: [{ delta, delta_label, label, date_label }],
//                                 earn: [{ id, label, amount_label, limit_label }], note } }
// Нараховує лише сервер (SQL award_spores за подіями: похід, чек-лист, трофей, запрошення).
// Гостю — 403 registration_required: «спори» лише в акаунті.
// ============================================================================

import { HttpError } from "../http.ts";
import { dateLabel } from "./picks-map.ts";

/** За що нараховуються «спори» — та сама таблиця, що в SQL (spores_daily_cap, тригери). */
export const SPORE_SOURCES = [
  { id: "safe_hike", label: "Безпечний похід: «Я вдома» без тривоги", short: "Безпечний похід", amount: 15, limit: "раз на добу" },
  { id: "checklist", label: "Чек-лист перед походом", short: "Чек-лист перед походом", amount: 3, limit: "раз на добу" },
  { id: "trophy", label: "Новий трофей", short: "Новий трофей", amount: 5, limit: "до 2 на добу" },
  { id: "referral", label: "Друг за запрошенням пройшов перший похід — обом", short: "Запрошений друг", amount: 50, limit: "до 5 запрошень" },
] as const;

const REASON_LABELS: Record<string, string> = Object.fromEntries(
  SPORE_SOURCES.map((s) => [s.id, s.short]),
);

/** «12 спор», «1 спора», «3 спори» — українські відмінки. */
export function sporesWord(n: number): string {
  const a = Math.abs(n) % 100, b = a % 10;
  if (a >= 11 && a <= 14) return "спор";
  if (b === 1) return "спора";
  if (b >= 2 && b <= 4) return "спори";
  return "спор";
}

export function sporesLabel(n: number): string {
  return `${n} ${sporesWord(n)}`;
}

interface SporesRow {
  balance?: unknown;
  history?: Array<{ delta?: unknown; reason?: unknown; created_at?: unknown }>;
}

export function sporesView(raw: unknown): Record<string, unknown> {
  const r = (raw ?? {}) as SporesRow;
  const balance = Math.max(0, Number(r.balance ?? 0) || 0);
  return {
    balance,
    balance_label: sporesLabel(balance),
    history: (Array.isArray(r.history) ? r.history : []).map((h) => {
      const delta = Number(h.delta ?? 0) || 0;
      return {
        delta,
        delta_label: `${delta > 0 ? "+" : "−"}${Math.abs(delta)}`,
        label: REASON_LABELS[String(h.reason)] ?? "Спори",
        date_label: dateLabel(h.created_at),
      };
    }),
    earn: SPORE_SOURCES.map((s) => ({
      id: s.id,
      label: s.label,
      amount_label: `+${s.amount}`,
      limit_label: s.limit,
    })),
    note: "Спори — для прикрас і подарунків. Рівня не змінюють, не купуються й не передаються.",
  };
}

interface SporesDb {
  rpc(fn: string, args: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function mySpores(db: SporesDb, user: { id: string; isAnonymous: boolean }): Promise<Record<string, unknown>> {
  if (user.isAnonymous) {
    throw new HttpError(403, "registration_required", "Спори — після входу через Google або Apple");
  }
  const { data, error } = await db.rpc("my_spores", { p_user_id: user.id, p_limit: 20 });
  if (error) {
    console.error("[v1-me] my_spores failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  return sporesView(data);
}
