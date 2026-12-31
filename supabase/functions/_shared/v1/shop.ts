// ============================================================================
// v1-shop — «Магазин» (ADR-021 §21.6.1; BACKEND_PLAN B9.6b)
//
// GET  v1-shop
//   → { data: { balance, balance_label, can_buy, guest_label,
//               groups: [{ kind, title, hint, equipped_id, items: [{ id, title, price, price_label, owned, equipped,
//                          available, status_label, season_label }] }], note } }
// POST v1-shop { action: "buy", item_id }               → { data: { ok, balance, balance_label, kind, item_id, label } }
// POST v1-shop { action: "equip", kind, item_id|null }  → { data: { ok, kind, item_id } }
//   Помилки: 403 registration_required · 404 item_not_found · 409 already_owned · 409 out_of_season ·
//            402 not_enough_spores (з balance і price) · 409 not_owned · 400 validation_error
//
// Покупка — ланцюжок у SQL (shop_buy): акаунт → товар є → у сезон → ще не куплено → вистачає → списати
// й видати однією транзакцією. Тут — валідація і тексти. Гість лише переглядає.
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import { assertMethod, type AuthUser, HttpError, ok, readJson, requireLimitedUser, type TokenVerifier } from "../http.ts";
import { sporesLabel } from "./spores.ts";

export interface ShopDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export interface ShopDeps {
  db: ShopDb;
  verify: TokenVerifier;
}

export const KINDS = ["profile_bg", "trophy_shelf", "pick_marker", "share_card"] as const;
type Kind = typeof KINDS[number];

const KIND_TEXT: Record<Kind, { title: string; hint: string }> = {
  profile_bg: { title: "Фон профілю", hint: "Шапка вашого профілю. Рамка рівня лишається за рівень" },
  trophy_shelf: { title: "Поличка трофеїв", hint: "На чому стоять ваші медальйони" },
  pick_marker: {
    title: "Значок моїх точок",
    hint: "Бачите ви й друзі, з якими ви поділилися точкою. Публічні точки — стандартні",
  },
  share_card: { title: "Листівка «Поділитися»", hint: "Оформлення прогнозу й знахідки, якими ви ділитесь" },
};

const MONTHS = ["січень", "лютий", "березень", "квітень", "травень", "червень", "липень", "серпень", "вересень",
  "жовтень", "листопад", "грудень"];

const ITEM_RE = /^[a-z0-9_]{2,40}$/;

export const GUEST_LABEL = "Купувати й вибирати — після входу через Google. Спори заробляються в акаунті";
const NOTE = "Куплене — назавжди. Спори не купуються за гроші й не дають переваг — лише вигляд";

const STATUS: Record<string, number> = {
  registration_required: 403,
  item_not_found: 404,
  already_owned: 409,
  out_of_season: 409,
  not_enough_spores: 402,
  not_owned: 409,
  invalid_kind: 400,
};

const MESSAGES: Record<string, string> = {
  registration_required: "Магазин — після входу через Google",
  item_not_found: "Цього товару вже немає в магазині",
  already_owned: "Уже куплено — його можна вибрати",
  out_of_season: "Цей товар продається лише в сезон",
  not_owned: "Спершу купіть цей товар",
  invalid_kind: "Невідомий вид товару",
};

/** «грудень–лютий», «вересень, жовтень»: місяці сезону підряд (з переходом через рік) — діапазоном. */
export function seasonLabel(months: unknown): string | null {
  if (!Array.isArray(months) || months.length === 0) return null;
  const set = [...new Set(months.map(Number).filter((m) => m >= 1 && m <= 12))];
  if (set.length === 0) return null;
  if (set.length === 12) return null;
  // один безперервний відрізок (зокрема через Новий рік) — діапазоном
  const prev = (m: number) => ((m + 10) % 12) + 1;
  const starts = set.filter((m) => !set.includes(prev(m)));
  if (starts.length === 1) {
    const s = starts[0];
    const e = ((s - 1 + set.length - 1) % 12) + 1;
    return set.length === 1 ? MONTHS[s - 1] : `${MONTHS[s - 1]}–${MONTHS[e - 1]}`;
  }
  return set.sort((a, b) => a - b).map((m) => MONTHS[m - 1]).join(", ");
}

/** Що людина вибрала в магазині: { profile_bg: id, trophy_shelf: id, … }. Збій — порожньо (профіль не ламаємо). */
export async function loadEquipped(db: ShopDb, userId: string, kinds: readonly string[] = KINDS): Promise<Record<string, string>> {
  try {
    const { data, error } = await db.from("user_equipped").select("kind, item_id").eq("user_id", userId);
    if (error || !Array.isArray(data)) return {};
    const out: Record<string, string> = {};
    for (const r of data as Array<{ kind?: unknown; item_id?: unknown }>) {
      if (typeof r.kind === "string" && typeof r.item_id === "string" && kinds.includes(r.kind)) out[r.kind] = r.item_id;
    }
    return out;
  } catch (e) {
    logProviderFailure("error", "[shop] user_equipped failed:", e);
    return {};
  }
}

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-shop] ${what} failed:`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

function validation(message: string): HttpError {
  return new HttpError(400, "validation_error", message);
}

interface ItemRow {
  id: string;
  kind: Kind;
  title: string;
  price: number;
  season_months: number[] | null;
  enabled: boolean;
  owned: boolean;
  equipped: boolean;
}

export function shopView(raw: unknown, isGuest: boolean): Record<string, unknown> {
  const r = (raw ?? {}) as { balance?: unknown; month?: unknown; items?: ItemRow[] };
  const balance = isGuest ? 0 : Math.max(0, Number(r.balance ?? 0) || 0);
  const month = Number(r.month) || 0;
  const items = Array.isArray(r.items) ? r.items : [];
  const groups = KINDS.map((kind) => {
    const list = items.filter((i) => i.kind === kind).map((i) => {
      const owned = !isGuest && i.owned === true;
      const inSeason = !Array.isArray(i.season_months) || i.season_months.includes(month);
      const available = i.enabled && inSeason && !owned;
      const season = seasonLabel(i.season_months);
      let status: string;
      if (owned) status = !isGuest && i.equipped ? "Вибрано" : "Куплено";
      else if (!inSeason) status = `У продажу: ${season}`;
      else if (balance < i.price) status = `Бракує ${sporesLabel(i.price - balance)}`;
      else status = "Можна купити";
      return {
        id: i.id,
        title: i.title,
        price: i.price,
        price_label: sporesLabel(i.price),
        owned,
        equipped: owned && i.equipped === true,
        available,
        season_label: season,
        status_label: status,
      };
    });
    return {
      kind,
      title: KIND_TEXT[kind].title,
      hint: KIND_TEXT[kind].hint,
      equipped_id: list.find((x) => x.equipped)?.id ?? null,
      items: list,
    };
  }).filter((g) => g.items.length > 0);
  return {
    balance,
    balance_label: sporesLabel(balance),
    can_buy: !isGuest,
    guest_label: isGuest ? GUEST_LABEL : null,
    groups,
    note: NOTE,
  };
}

function asObject(body: unknown): Record<string, unknown> {
  if (!body || typeof body !== "object" || Array.isArray(body)) throw validation("Очікується JSON-об'єкт");
  return body as Record<string, unknown>;
}

function fail(res: Record<string, unknown>): never {
  const code = String(res.code ?? "");
  if (code === "not_enough_spores") {
    const balance = Number(res.balance ?? 0), price = Number(res.price ?? 0);
    throw new HttpError(402, code, `Бракує ${sporesLabel(Math.max(0, price - balance))}: є ${sporesLabel(balance)}, потрібно ${sporesLabel(price)}`);
  }
  const status = STATUS[code];
  if (!status) dbFail("shop result", res);
  throw new HttpError(status, code, MESSAGES[code] ?? "Не вдалося");
}

async function buy(db: ShopDb, user: AuthUser, body: Record<string, unknown>) {
  const item = body.item_id;
  if (typeof item !== "string" || !ITEM_RE.test(item)) throw validation("item_id: некоректний товар");
  const { data, error } = await db.rpc("shop_buy", { p_user_id: user.id, p_item_id: item });
  if (error) dbFail("shop_buy", error);
  const res = (data ?? {}) as Record<string, unknown>;
  if (res.ok !== true) fail(res);
  const balance = Number(res.balance ?? 0);
  return {
    ok: true,
    balance,
    balance_label: sporesLabel(balance),
    kind: res.kind,
    item_id: res.item_id,
    label: `Куплено за ${sporesLabel(Number(res.price ?? 0))} і вибрано`,
  };
}

async function equip(db: ShopDb, user: AuthUser, body: Record<string, unknown>) {
  const kind = body.kind;
  if (typeof kind !== "string" || !(KINDS as readonly string[]).includes(kind)) throw validation("kind: невідомий вид");
  const item = body.item_id ?? null;
  if (item !== null && (typeof item !== "string" || !ITEM_RE.test(item))) throw validation("item_id: некоректний товар");
  const { data, error } = await db.rpc("shop_equip", { p_user_id: user.id, p_kind: kind, p_item_id: item });
  if (error) dbFail("shop_equip", error);
  const res = (data ?? {}) as Record<string, unknown>;
  if (res.ok !== true) fail(res);
  return { ok: true, kind, item_id: item };
}

export async function handleShop(req: Request, deps: ShopDeps): Promise<Response> {
  assertMethod(req, ["GET", "POST"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-shop");
  const path = new URL(req.url).pathname.replace(/\/+$/, "");
  if (!/\/v1-shop$/.test(path)) throw new HttpError(404, "not_found", "Невідомий шлях");

  if (req.method === "GET") {
    const { data, error } = await deps.db.rpc("my_shop", { p_user_id: user.id });
    if (error) dbFail("my_shop", error);
    return ok(shopView(data, user.isAnonymous), req);
  }

  const body = asObject(await readJson(req));
  // Гостю — одразу 403, без запиту до бази
  if (user.isAnonymous) throw new HttpError(403, "registration_required", MESSAGES.registration_required);
  if (body.action === "buy") return ok(await buy(deps.db, user, body), req);
  if (body.action === "equip") return ok(await equip(deps.db, user, body), req);
  throw validation("action: buy або equip");
}
