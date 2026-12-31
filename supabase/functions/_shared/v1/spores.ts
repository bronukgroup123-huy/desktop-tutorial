// ============================================================================
// B9.6a: «спори» — екран балансу (ADR-021 §21.6, §21.6.1)
//
// GET v1-me?spores=1 → { data: {
//   balance, balance_label,
//   history: [{ delta, delta_label, label, date_label }],             — журнал (нараховано / скасовано)
//   pending: [{ label, amount_label, status_label }],                 — перевіряється / нараховується
//   rejected: [{ label, reason_label, date_label }],                  — не зараховано (14 днів)
//   earn: [{ id, label, amount_label, limit_label }],                 — за що (з reward_rules)
//   note } }
// GET  v1-me?cat=1     → { data: { available, ready, claimed, amount, label, … } } — подарунок від кота
// POST v1-me/cat-gift  → { data: { awarded, amount, balance, label } } — забрати (раз на добу, PO 2026-12-16)
// GET  v1-me?rewards=1 → { data: { items: [{ id, amount, kind, label }], balance } } — нові нарахування для анімації
// POST v1-me/rewards/seen { upto } → { data: { seen } }       — анімацію показано до upto включно
// POST v1-me/milestone { event: "postcard" } → { data: { recorded } } — листівку надіслано (раз; PO 2026-12-16)
// Нараховує лише сервер — ланцюжками перевірок (process_reward_claims). Гостю — 403.
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import { HttpError } from "../http.ts";
import { dateLabel } from "./picks-map.ts";

type Params = Record<string, unknown>;
interface Rule { kind: string; amount: number; daily_cap: number | null; hold_minutes: number; params: Params }

const KIND_LABELS: Record<string, string> = {
  safe_hike: "Безпечний похід",
  checklist: "Чек-лист перед походом",
  trophy: "Новий трофей",
  referral: "Запрошений друг",
  revoke: "Скасовано",
  shop: "Покупка в магазині",
  download: "Завантаження для офлайну",
  certificate: "Сертифікат знань",
  cat_gift: "Подарунок від кота",
  first_purchase: "Перша покупка",
  level_up: "Новий рівень",
  first_share: "Перша точка для друга",
  first_friend: "Перший друг",
  first_hike: "Перший похід",
  first_area: "Перша область для аналізу",
  first_find: "Перша підтверджена знахідка",
  first_postcard: "Перша листівка",
  first_test: "Перший пройдений тест",
};

/** Разові нагороди за перші кроки й рівні — у «Як заробити» не показуються (PO 2026-12-16). */
export const ONE_TIME_KINDS = new Set([
  "first_purchase", "level_up", "first_share", "first_friend", "first_hike", "first_area",
  "first_find", "first_postcard", "first_test",
]);

/** Підпис під лічильником анімації: «за першу покупку». */
const FEED_LABELS: Record<string, string> = {
  safe_hike: "за безпечний похід",
  checklist: "за чек-лист",
  trophy: "за новий трофей",
  referral: "за запрошеного друга",
  download: "за завантаження",
  certificate: "за сертифікат",
  cat_gift: "подарунок від кота",
  first_purchase: "за першу покупку",
  level_up: "за новий рівень",
  first_share: "за першу точку для друга",
  first_friend: "за першого друга",
  first_hike: "за перший похід",
  first_area: "за першу область",
  first_find: "за першу знахідку",
  first_postcard: "за першу листівку",
  first_test: "за перший тест",
};

const num = (p: Params | undefined, k: string, d: number) => {
  const v = Number(p?.[k]);
  return Number.isFinite(v) ? v : d;
};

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

/** «через 2 год», «через 3 доби», «одразу». */
export function holdLabel(minutes: number): string {
  if (minutes <= 0) return "одразу";
  if (minutes < 60) return `через ${minutes} хв`;
  if (minutes < 1440) return `через ${Math.round(minutes / 60)} год`;
  const d = Math.round(minutes / 1440);
  return `через ${d} ${d === 1 ? "добу" : d >= 2 && d <= 4 ? "доби" : "діб"}`;
}

function capLabel(cap: number | null): string | null {
  if (cap === null || cap === undefined) return null;
  return cap === 1 ? "раз на добу" : `до ${cap} на добу`;
}

function earnLabel(r: Rule): string {
  const p = r.params;
  switch (r.kind) {
    case "safe_hike":
      return `Безпечний похід: «Я вдома» без тривоги, від ${num(p, "min_minutes", 30)} хв і від ${
        num(p, "min_walked_m", 1000) / 1000
      } км пішки`;
    case "checklist":
      return "Чек-лист перед безпечним походом";
    case "trophy":
      return "Новий трофей";
    case "referral":
      return "Друг за запрошенням пройшов перший безпечний похід — обом";
    case "download":
      return "Завантаження для офлайну: карта області, фото довідника, ШІ-розпізнавач";
    case "certificate":
      return "Сертифікат знань: пройдіть усі тести «Навчання» й заберіть нагороду на сертифікаті в хатинці";
    case "cat_gift":
      return "Подарунок від кота: раз на день знайдіть кота в одній із кімнат хатинки й торкніться його";
    default:
      return KIND_LABELS[r.kind] ?? "Спори";
  }
}

/** Чому не зараховано — за назвою кроку ланцюжка, з порогами з правил. */
export function reasonLabel(reason: string | null, rule: Rule | undefined): string {
  const p = rule?.params;
  switch (reason) {
    case "account": return "Потрібен акаунт";
    case "hike_closed_home": return "Похід завершено не кнопкою «Я вдома» або була тривога чи SOS";
    case "hike_duration":
      return `Тривалість не в межах ${num(p, "min_minutes", 30)} хв – ${Math.round(num(p, "max_minutes", 960) / 60)} год`;
    case "hike_walked": return `Пройдено менше ${num(p, "min_walked_m", 1000) / 1000} км або замало точок GPS`;
    case "hike_speed": return "Швидкість не схожа на піший похід";
    case "daily_cap": return "Ліміт на добу вже використано";
    case "checklist_done": return "Чек-лист не пройдено";
    case "safe_hike_passed": return "Похід не зараховано як безпечний";
    case "trophy_present":
    case "trophy_still_earned": return "Трофей більше не підтверджено";
    case "referral_valid": return "Запрошення недійсне";
    case "invitee_account": return "Друг ще без акаунта";
    case "invitee_safe_hike": return "Друг ще не пройшов безпечний похід";
    case "inviter_limit": return `Уже отримано ${num(p, "inviter_limit", 5)} бонусів за запрошення`;
    case "expired": return "Час перевірки минув";
    case "revoked": return "Скасовано";
    default: return "Не зараховано";
  }
}

/** «+5» або для подарунка від кота — «+2–5» (сума випадкова в межах правила). */
function amountLabel(r: Rule): string {
  if (r.kind === "cat_gift") {
    const min = num(r.params, "min", 2), max = Math.min(r.amount, num(r.params, "max", r.amount));
    return min < max ? `+${min}–${max}` : `+${max}`;
  }
  return `+${r.amount}`;
}

/** «14:30» за Києвом. */
function kyivTime(iso: unknown): string {
  const d = new Date(String(iso));
  if (Number.isNaN(d.getTime())) return "";
  return new Intl.DateTimeFormat("uk-UA", { timeZone: "Europe/Kyiv", hour: "2-digit", minute: "2-digit" }).format(d);
}

interface SporesRow {
  balance?: unknown;
  history?: Array<{ delta?: unknown; reason?: unknown; created_at?: unknown }>;
  claims?: Array<{ kind?: unknown; status?: unknown; reason?: unknown; eligible_at?: unknown; event_at?: unknown }>;
  rules?: Rule[];
}

export function sporesView(raw: unknown): Record<string, unknown> {
  const r = (raw ?? {}) as SporesRow;
  const balance = Math.max(0, Number(r.balance ?? 0) || 0);
  const rules = Array.isArray(r.rules) ? r.rules : [];
  const rule = (k: unknown) => rules.find((x) => x.kind === k);
  const claims = Array.isArray(r.claims) ? r.claims : [];
  return {
    balance,
    balance_label: sporesLabel(balance),
    history: (Array.isArray(r.history) ? r.history : []).map((h) => {
      const delta = Number(h.delta ?? 0) || 0;
      return {
        delta,
        delta_label: `${delta > 0 ? "+" : "−"}${Math.abs(delta)}`,
        label: KIND_LABELS[String(h.reason)] ?? "Спори",
        date_label: dateLabel(h.created_at),
      };
    }),
    pending: claims.filter((c) => c.status === "pending" || c.status === "held").map((c) => {
      const rl = rule(c.kind);
      const eligible = c.status === "held" && c.eligible_at ? new Date(String(c.eligible_at)) : null;
      const sameDay = eligible && dateLabel(c.eligible_at) === dateLabel(new Date().toISOString());
      return {
        label: KIND_LABELS[String(c.kind)] ?? "Спори",
        amount_label: rl?.amount ? amountLabel(rl) : null,
        status_label: eligible
          ? `Нарахується ${sameDay ? "" : `${dateLabel(c.eligible_at)} `}після ${kyivTime(c.eligible_at)}`
          : "Перевіряється",
      };
    }),
    rejected: claims.filter((c) => c.status === "rejected").map((c) => ({
      label: KIND_LABELS[String(c.kind)] ?? "Спори",
      reason_label: reasonLabel(c.reason ? String(c.reason) : null, rule(c.kind)),
      date_label: dateLabel(c.event_at),
    })),
    earn: rules.filter((x) => !ONE_TIME_KINDS.has(x.kind)).map((x) => ({
      id: x.kind,
      label: earnLabel(x),
      amount_label: amountLabel(x),
      limit_label: [
        capLabel(x.daily_cap),
        x.kind === "referral" ? `до ${num(x.params, "inviter_limit", 5)} запрошень` : null,
        x.kind === "download" ? "за кожне — один раз" : null,
        x.kind === "certificate" ? "один раз" : null,
        x.hold_minutes > 0 ? `зараховується ${holdLabel(x.hold_minutes)}` : null,
      ].filter(Boolean).join(" · ") || null,
    })),
    note: "Спори — для прикрас і подарунків. Рівня не змінюють, не купуються й не передаються. " +
      "Кожну подію сервер перевіряє, перш ніж нарахувати.",
  };
}

interface SporesDb {
  rpc(fn: string, args: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function mySpores(db: SporesDb, user: { id: string; isAnonymous: boolean }): Promise<Record<string, unknown>> {
  if (user.isAnonymous) {
    throw new HttpError(403, "registration_required", "Спори — після входу через Google");
  }
  const { data, error } = await db.rpc("my_spores", { p_user_id: user.id, p_limit: 20 });
  if (error) {
    logProviderFailure("error", "[v1-me] my_spores failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  return sporesView(data);
}

// ─── Подарунок від кота (PO 2026-12-16) ──────────────────────────────────────
// Кіт ходить кімнатами хатинки; раз на добу (з півночі за Києвом, PO 2026-12-20) перше пробудження
// кота дає подарунок — 2–5 спор. Час, сума й одноразовість — лише в SQL (cat_gift); клієнт лише питає.

const CAT_STATUS: Record<string, number> = {
  registration_required: 403,
  not_ready: 409,
  reward_disabled: 409,
};

async function catRpc(db: SporesDb, user: { id: string }, claim: boolean): Promise<Record<string, unknown>> {
  const { data, error } = await db.rpc("cat_gift", { p_user_id: user.id, p_claim: claim });
  if (error) {
    logProviderFailure("error", "[v1-me] cat_gift failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  const r = (data ?? {}) as Record<string, unknown>;
  if (r.ok !== true) {
    const code = String(r.code ?? "reward_disabled");
    throw new HttpError(CAT_STATUS[code] ?? 409, code, String(r.message ?? "Подарунок зараз недоступний"));
  }
  return r;
}

function catGuest(user: { isAnonymous: boolean }) {
  // у гостя немає профілю — ні спор, ні подарунків (ADR-001); у базу не йдемо
  if (user.isAnonymous) {
    throw new HttpError(403, "registration_required", "Подарунки від кота — після входу через Google");
  }
}

/** Стан подарунка на сьогодні: чи вже чекає кіт із подарунком, чи забрано. */
export async function catGiftState(db: SporesDb, user: { id: string; isAnonymous: boolean }): Promise<Record<string, unknown>> {
  catGuest(user);
  const r = await catRpc(db, user, false);
  const claimed = r.claimed === true;
  const amount = Number(r.amount) || null;
  return {
    available: r.available !== false,
    ready: r.ready === true,
    claimed,
    amount: claimed ? amount : null,
    label: r.available === false
      ? null
      : claimed
      ? `Сьогодні кіт уже приніс ${sporesLabel(amount ?? 0)}`
      : r.ready === true
      ? "Кіт щось приніс — знайдіть його в хатинці"
      : null,
  };
}

/** Забрати сьогоднішній подарунок. Повтор того ж дня нічого не нараховує. */
export async function claimCatGift(db: SporesDb, user: { id: string; isAnonymous: boolean }): Promise<Record<string, unknown>> {
  catGuest(user);
  const r = await catRpc(db, user, true);
  const awarded = r.awarded === true;
  const amount = Number(r.amount) || 0;
  return {
    awarded,
    amount,
    balance: Number(r.balance) || 0,
    label: awarded ? `+${sporesLabel(amount)} — подарунок від кота` : "Сьогодні кіт уже приніс подарунок",
  };
}

// ─── Стрічка нарахувань для анімації (UI-032, PO 2026-12-16) ─────────────────
// Застосунок питає, що нараховано, але ще не показано; програє монетки й ставить позначку «показано».
// Разові нагороди за перші кроки сервер перевіряє тут же (reward_feed) — приходять одразу після дії.

/** Нові нарахування. Гостю — порожньо (у нього немає спор), у базу не йдемо. */
export async function rewardFeed(db: SporesDb, user: { id: string; isAnonymous: boolean }): Promise<Record<string, unknown>> {
  if (user.isAnonymous) return { items: [], balance: 0 };
  const { data, error } = await db.rpc("reward_feed", { p_user_id: user.id, p_limit: 20 });
  if (error) {
    logProviderFailure("error", "[v1-me] reward_feed failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  const r = (data ?? {}) as { ok?: unknown; items?: Array<Record<string, unknown>>; balance?: unknown };
  if (r.ok !== true) return { items: [], balance: 0 };
  return {
    items: (Array.isArray(r.items) ? r.items : []).map((i) => {
      const kind = String(i.reason ?? "");
      return { id: Number(i.id), amount: Number(i.delta) || 0, kind, label: FEED_LABELS[kind] ?? null };
    }).filter((i) => Number.isFinite(i.id) && i.amount > 0),
    balance: Math.max(0, Number(r.balance) || 0),
  };
}

/** Анімацію показано до [upto] включно (лише вперед; сервер не пускає за межі свого журналу). */
export async function rewardFeedSeen(
  db: SporesDb,
  user: { id: string; isAnonymous: boolean },
  body: unknown,
): Promise<Record<string, unknown>> {
  const upto = (body as { upto?: unknown } | null)?.upto;
  if (typeof upto !== "number" || !Number.isSafeInteger(upto) || upto < 0) {
    throw new HttpError(400, "validation_error", "upto — номер останнього показаного нарахування");
  }
  if (user.isAnonymous) return { seen: null };
  const { data, error } = await db.rpc("reward_feed_seen", { p_user_id: user.id, p_upto: upto });
  if (error) {
    logProviderFailure("error", "[v1-me] reward_feed_seen failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  const seen = (data as { seen?: unknown } | null)?.seen;
  return { seen: seen === null || seen === undefined ? null : Number(seen) };
}

const MILESTONE_EVENTS = new Set(["postcard"]);

/** Подія від застосунку, якої сервер сам не бачить (листівку надіслано). Раз; нарахування — ланцюжком. */
export async function recordMilestone(
  db: SporesDb,
  user: { id: string; isAnonymous: boolean },
  body: unknown,
): Promise<Record<string, unknown>> {
  const event = (body as { event?: unknown } | null)?.event;
  if (typeof event !== "string" || !MILESTONE_EVENTS.has(event)) {
    throw new HttpError(400, "validation_error", "event — postcard");
  }
  if (user.isAnonymous) return { recorded: false };
  const { data, error } = await db.rpc("record_milestone", { p_user_id: user.id, p_kind: event });
  if (error) {
    logProviderFailure("error", "[v1-me] record_milestone failed:", error);
    throw new HttpError(500, "db_error", "Помилка бази даних");
  }
  return { recorded: (data as { recorded?: unknown } | null)?.recorded === true };
}
