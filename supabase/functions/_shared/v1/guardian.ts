// ============================================================================
// v1-guardian — Наглядач лише в застосунку, серед друзів (ADR-022; BACKEND_PLAN B4.4,
// B4.7, B4.8, B4.9, B4.11)
//
// GET  v1-guardian               → { guardians, invites, watching, hike, watched, limits, telegram }
// GET  v1-guardian?hike=<id>[&since=<ISO>] → { hike } — похід для Наглядача / власника:
//      статус, останнє місце, батарея, маршрут, трек (з `since` — лише нові точки),
//      «Передати рятувальникам» (координати великими цифрами + текст SMS на 112)
// POST v1-guardian { action, ... }:
//      invite | accept_invite | decline_invite | remove | resign   — Наглядачі (згода один раз)
//      start { route, expected_return, guardian_ids, client_id, checklist_done? } — «Йду в ліс»
//      track { hike_id, points, battery? }                         — живий трек
//      ok | extend { hike_id }                                     — «Все добре?» / +1 год
//      sos | sos_cancel | finish { hike_id, used_home_nav? }
//      telegram_link | telegram_unlink                             — тривоги в Telegram
//
// Правила: гість — 403 registration_required (ADR-001); Наглядач — лише друг, що погодився;
// 1 Наглядач у поході безкоштовно, до 3 — Pro (`pro_required`); маршрут обов'язковий.
// Координати й трек — лише власнику й Наглядачам незакритого походу; після «Я вдома» трек
// видаляється. Push і Telegram — **без координат** («🔴 @Олена — SOS. Відкрийте застосунок»).
// «Все добре?» і тривоги за розкладом — v1-guardian-tick (`handleGuardianTick`).
// ============================================================================

import {
  assertMethod,
  assertRegistered,
  HttpError,
  ok,
  readJson,
  requireLimitedUser,
  type AuthUser,
  type TokenVerifier,
} from "../http.ts";
import { logProviderFailure } from "../log-safe.ts";
import {handleArchive,isArchivePath} from "./guardian-archive.ts";
import { publicAvatar } from "./avatars.ts";

export interface GuardianDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export interface PushMessage {
  title: string;
  body: string;
  data: Record<string, string>;
}

export interface GuardianDeps {
  db: GuardianDb;
  verify: TokenVerifier;
  send?: (token: string, msg: PushMessage, urgent: boolean) => Promise<{ ok: boolean; unregistered?: boolean }>;
  /** Telegram: надіслати текст у чат; немає бота — undefined. */
  telegram?: (chatId: number, text: string) => Promise<boolean>;
  /** Ім'я бота (@…) для посилання «Отримувати тривоги в Telegram»; немає — Telegram вимкнено. */
  telegramBot?: string | null;
  /** Pro `guardians_3` (B6.3): до 3 Наглядачів у поході. */
  hasGuardians3?: (userId: string) => Promise<boolean>;
  now?: () => Date;
  /** Випадковий код для Telegram (тести). */
  randomCode?: () => string;
}

export const FREE_GUARDIANS = 1;
export const PRO_GUARDIANS = 3;
export const MAX_LINKS = 10;
export const MAX_ROUTE_POINTS = 50;
export const MAX_TRACK_BATCH = 500;
export const LOW_ACCURACY_M = 100;
export const CHECK_ANSWER_MIN = 15;
export const OK_SNOOZE_MIN = 30;
export const EXTEND_MIN = 60;
export const MIN_RETURN_MIN = 10;
export const MAX_RETURN_H = 24;
/** Без сигналу довше — Наглядач бачить «немає зв'язку N хв». */
export const NO_SIGNAL_MIN = 20;
/** Наскільки годинник телефону може поспішати, перш ніж час точок виправляємо. */
const CLOCK_TOLERANCE_MS = 2 * 60000;

export type HikeStatus = "active" | "check" | "alert" | "sos" | "closed";

// ─── Допоміжне ─────────────────────────────────────────────────────────────

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-guardian] ${what} failed`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

function bad(message: string): HttpError {
  return new HttpError(422, "validation_error", message);
}

/** «18:30» за Києвом. */
export function kyivTime(iso: string | Date): string {
  return new Intl.DateTimeFormat("uk-UA", { timeZone: "Europe/Kyiv", hour: "2-digit", minute: "2-digit", hour12: false })
    .format(new Date(iso));
}

/** «14:00», а якщо це не сьогодні за Києвом — «20.11 14:00»: SOS може тривати кілька днів. */
export function kyivWhen(iso: string | Date, now: Date): string {
  const day = (d: Date) =>
    new Intl.DateTimeFormat("uk-UA", { timeZone: "Europe/Kyiv", day: "2-digit", month: "2-digit" }).format(d);
  const year = (d: Date) => new Intl.DateTimeFormat("en", { timeZone: "Europe/Kyiv", year: "numeric" }).format(d);
  const at = new Date(iso);
  if (year(at) !== year(now)) return `${day(at)}.${year(at)} ${kyivTime(at)}`;
  return day(at) === day(now) ? kyivTime(at) : `${day(at)} ${kyivTime(at)}`;
}

/** «5 хв тому» / «2 год 10 хв тому». */
export function agoLabel(iso: string | null, now: Date): string | null {
  if (!iso) return null;
  const min = Math.max(0, Math.round((now.getTime() - new Date(iso).getTime()) / 60000));
  if (min < 1) return "щойно";
  if (min < 60) return `${min} хв тому`;
  const h = Math.floor(min / 60), m = min % 60;
  return m === 0 ? `${h} год тому` : `${h} год ${m} хв тому`;
}

interface UserRow {
  id: string;
  handle: string | null;
  name: string | null;
  avatar: Record<string, unknown> | null;
}

function person(u: UserRow | undefined, id: string) {
  return {
    id,
    handle: u?.handle ?? null,
    name: u?.name ?? null,
    avatar: publicAvatar(u?.avatar),
  };
}

const at = (u: UserRow | undefined) => (u?.handle ? `@${u.handle}` : "Грибник");

async function loadUsers(db: GuardianDb, ids: string[]): Promise<Map<string, UserRow>> {
  const uniq = [...new Set(ids)];
  if (uniq.length === 0) return new Map();
  const { data, error } = await db.from("users").select("id, handle, name, avatar").in("id", uniq);
  if (error) dbFail("users select", error);
  return new Map(((data ?? []) as UserRow[]).map((u) => [u.id, u]));
}

async function requireMe(db: GuardianDb, user: AuthUser): Promise<UserRow> {
  assertRegistered(user);
  const { data, error } = await db.from("users").select("id, handle, name, avatar").eq("id", user.id).maybeSingle();
  if (error) dbFail("users select", error);
  const row = data as UserRow | null;
  if (!row) throw new HttpError(404, "me_not_found", "Профіль не знайдено");
  if (!row.handle) throw new HttpError(409, "profile_required", "Спершу придумайте нік — так друзі вас знайдуть");
  return row;
}

async function areFriends(db: GuardianDb, a: string, b: string): Promise<boolean> {
  const { data, error } = await db.rpc("are_friends", { p_a: a, p_b: b });
  if (error) dbFail("are_friends", error);
  return data === true;
}

// ─── Сповіщення (без координат) ────────────────────────────────────────────

// Прийняття сервісом не засвідчує, що людина прочитала повідомлення.
type SosDispatch = "provider_accepted" | "no_guardians" | "unconfirmed";

/** Сервіс сповіщень, що завис, не має затримувати відповідь на SOS: чекаємо й вважаємо невдачею. */
const SEND_TIMEOUT_MS = 10_000;

async function inTime(task: Promise<boolean>): Promise<boolean> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      task,
      new Promise<boolean>((resolve) => {
        timer = setTimeout(() => resolve(false), SEND_TIMEOUT_MS);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

/** Остання перевірка перед самим надсиланням; `false` — надсилати вже не треба. */
type Ready = () => Promise<boolean>;

/** [only] — надіслати лише на цей телефон і лише якщо він належить цій людині. */
async function pushTo(
  deps: GuardianDeps, userId: string, msg: PushMessage, urgent: boolean, only: string | null = null, ready?: Ready,
): Promise<boolean> {
  const send = deps.send;
  if (!send) return false;
  try {
    const { data, error } = await deps.db.rpc("push_tokens_of", { p_user: userId });
    if (error) return false;
    const all = (data ?? []) as string[];
    const targets = only === null ? all.slice(0, 5) : all.filter((t) => t === only);
    if (targets.length === 0 || (ready && !await ready())) return false;
    const results = await Promise.allSettled(targets.map(async (token) => {
      const r = await send(token, msg, urgent);
      if (r.unregistered) await deps.db.from("push_devices").delete().eq("token", token);
      return r.ok;
    }));
    return results.some((r) => r.status === "fulfilled" && r.value);
  } catch {
    console.error("[v1-guardian] push unavailable");
    return false;
  }
}

async function telegramTo(deps: GuardianDeps, userIds: string[], text: string, ready?: Ready): Promise<boolean> {
  const telegram = deps.telegram;
  if (!telegram || userIds.length === 0) return false;
  try {
    const { data, error } = await deps.db.from("guardian_telegram").select("user_id, chat_id").in("user_id", userIds);
    if (error) return false;
    const chats = (data ?? []) as Array<{ chat_id: number }>;
    if (chats.length === 0 || (ready && !await ready())) return false;
    const results = await Promise.allSettled(chats.map(async (r) => await telegram(Number(r.chat_id), text)));
    return results.some((r) => r.status === "fulfilled" && r.value);
  } catch {
    console.error("[v1-guardian] Telegram unavailable");
    return false;
  }
}

/**
 * Хто з цих людей має куди отримати тривогу: телефон із ввімкненими сповіщеннями або Telegram.
 * `null` — дізнатися не вдалося (тоді нікого не лякаємо й нічого не обіцяємо).
 */
async function reachable(deps: GuardianDeps, ids: string[]): Promise<Set<string> | null> {
  const uniq = [...new Set(ids)];
  if (uniq.length === 0) return new Set();
  try {
    const none = Promise.resolve({ data: [], error: null });
    const found = await Promise.all([
      deps.send ? deps.db.from("push_devices").select("user_id").in("user_id", uniq) : none,
      deps.telegram ? deps.db.from("guardian_telegram").select("user_id").in("user_id", uniq) : none,
    ]);
    if (found.some((r) => r.error)) return null;
    return new Set(found.flatMap((r) => (r.data ?? []) as Array<{ user_id: string }>).map((r) => r.user_id));
  } catch {
    return null;
  }
}

/**
 * «Перевірити сповіщення»: пробна тривога самому собі — тими самими каналами, що й справжня.
 * [token] — телефон, на якому натиснули: перевіряємо саме його, а не інший пристрій акаунта.
 */
async function testAlert(deps: GuardianDeps, me: UserRow, token: string | null) {
  const msg: PushMessage = {
    title: "Пробна тривога",
    body: "Так виглядатиме сповіщення, якщо друг натисне SOS. Зараз усе гаразд",
    data: { type: "guardian_test" },
  };
  const [push, telegram] = await Promise.all([
    inTime(pushTo(deps, me.id, msg, true, token)),
    inTime(telegramTo(deps, [me.id], `${msg.title}. ${msg.body}`)),
  ]);
  if (!push && !telegram) {
    if (!deps.send && !deps.telegram) throw new HttpError(503, "alerts_unavailable", "Сервіс сповіщень зараз не працює. Спробуйте пізніше");
    throw new HttpError(409, "alerts_unreachable", "Пробну тривогу не вдалося надіслати. Увімкніть сповіщення: Профіль → Налаштування → Сповіщення й дозволи");
  }
  // Telegram дійде, а телефон — ні: приховати це не можна.
  if (!push && token !== null) {
    return { push, telegram, done_label: "На цей телефон надіслати не вдалося, лише в Telegram. Вимкніть і знову ввімкніть «Сповіщення»" };
  }
  const where = [push ? "на телефон" : null, telegram ? "у Telegram" : null].filter(Boolean).join(" і ");
  return { push, telegram, done_label: `Пробну тривогу надіслано ${where}. Якщо її немає за хвилину — перевірте дозволи телефону` };
}

export type GuardianEvent = "start" | "alert" | "sos" | "sos_cancel" | "ok" | "extend" | "finish" | "autoclose";

/** Текст Наглядачам: лише хто й що; місце — тільки в застосунку після входу (§22.2). */
export function guardianMessage(ev: GuardianEvent, who: string, expectedReturn: string): PushMessage & { urgent: boolean } {
  const back = kyivTime(expectedReturn);
  const m: Record<GuardianEvent, [string, string, boolean]> = {
    start: ["Ви — Наглядач", `${who} вирушає в ліс · повернення до ${back}. Відкрийте застосунок, щоб бачити похід`, false],
    alert: ["🟠 Немає відповіді", `${who} не відповідає на «Все добре?». Відкрийте застосунок`, true],
    sos: ["🔴 SOS", `${who} — SOS. Відкрийте застосунок`, true],
    sos_cancel: ["SOS скасовано", `${who}: SOS скасовано, все гаразд`, true],
    ok: ["Все добре", `${who} відповідає: все добре`, false],
    extend: ["Похід продовжено", `${who} продовжує похід до ${back}`, false],
    finish: ["Вдома", `${who} вдома. Похід завершено`, false],
    autoclose: ["Похід закрито", `Похід ${who} закрито автоматично`, false],
  };
  const [title, body, urgent] = m[ev];
  return { title, body, urgent, data: { type: `hike_${ev}` } };
}

/** Звичайні повідомлення (старт, продовження, «вдома») — одна спроба. Тривоги — через чергу нижче. */
async function notifyGuardians(deps: GuardianDeps, hike: HikeRow, owner: UserRow | undefined, ev: GuardianEvent): Promise<void> {
  const ids = await hikeGuardianIds(deps.db, hike.id);
  if (ids.length === 0) return;
  const msg = guardianMessage(ev, at(owner), hike.expected_return);
  msg.data.hike_id = hike.id;
  await Promise.all([
    ...ids.map((g) => pushTo(deps, g, msg, msg.urgent)),
    telegramTo(deps, ids, `${msg.title}\n${msg.body}`),
  ]);
}

// ─── Черга тривог (guardian_outbox) ────────────────────────────────────────

interface OutboxRow {
  id: number;
  hike_id: string;
  recipient_id: string;
  kind: "sos" | "alert" | "guardian_left" | "check" | "alert_owner";
  channel: "push" | "telegram";
  owner_id: string;
  expected_return: string;
  /** Номер цієї спроби: невдача старої спроби не звільняє рядок, який уже надсилає нова. */
  attempt: number;
}

/** Власнику: Наглядач відмовився, видалив акаунт або ви більше не друзі. */
const GUARDIAN_LEFT: PushMessage = {
  title: "⚠️ Похід без Наглядача",
  body: "За вашим походом більше ніхто не стежить. Повідомте близьких, де ви, або почніть новий похід з іншим Наглядачем",
  data: { type: "hike_guardian_left" },
};

/** Власнику: настав час повернення / Наглядачам уже пішла тривога. */
const OWNER_PROMPTS: Record<"check" | "alert_owner" | "guardian_left", PushMessage> = {
  guardian_left: GUARDIAN_LEFT,
  check: {
    title: "Все добре?",
    body: `Настав час повернення. Відповідайте — інакше за ${CHECK_ANSWER_MIN} хв спробуємо сповістити Наглядача`,
    data: { type: "hike_check" },
  },
  alert_owner: {
    title: "Тривога активна",
    body: "Ви не відповіли на «Все добре?». Якщо все гаразд — відкрийте застосунок і натисніть «Так, все добре»",
    data: { type: "hike_alert_owner" },
  },
};

/**
 * Надіслати тривоги з черги. Рядок з'явився в БД разом зі зміною стану походу; невдала спроба
 * лишається в черзі для v1-guardian-tick. [hikeId] — лише цей похід, без паузи між спробами.
 */
interface OutboxHealth {
  claimed: number;
  accepted: number;
  not_accepted: number;
  claim_failed: boolean;
  result_failures: number;
}

/**
 * Чи рядок досі чекає саме на цю спробу. Дізнатися не вдалося — надсилаємо: дубль кращий за втрачену тривогу.
 * Читаємо безпосередньо перед надсиланням: доки шукали телефон людини, SOS могли скасувати, похід — закрити
 * (тоді рядка немає зовсім), а сам рядок — забрати наступна спроба.
 */
async function stillMine(deps: GuardianDeps, r: OutboxRow): Promise<boolean> {
  try {
    const { data, error } = await deps.db.from("guardian_outbox").select("id, status, attempts").in("id", [r.id]);
    if (error || !Array.isArray(data)) return true;
    const row = (data as Array<{ id: number; status: string; attempts?: number }>).find((x) => x.id === r.id);
    return row !== undefined && row.status !== "cancelled" && row.status !== "sent" &&
      (row.attempts === undefined || row.attempts === r.attempt);
  } catch {
    return true;
  }
}

async function dispatchOutbox(deps: GuardianDeps, now: Date, hikeId: string | null = null): Promise<OutboxHealth> {
  const health: OutboxHealth = { claimed: 0, accepted: 0, not_accepted: 0, claim_failed: false, result_failures: 0 };
  let rows: OutboxRow[];
  try {
    const { data, error } = await deps.db.rpc("guardian_outbox_take", { p_now: now.toISOString(), p_hike: hikeId });
    if (error) throw error;
    rows = (data ?? []) as OutboxRow[];
    if (!Array.isArray(rows)) throw new Error("invalid claim result");
  } catch (error) {
    health.claim_failed = true;
    logProviderFailure("error", "[v1-guardian] outbox claim failed", error);
    return health;
  }
  health.claimed = rows.length;
  if (rows.length === 0) return health;
  // Без ніка тривога теж потрібна: збій читання профілю не зупиняє надсилання.
  const owners = await loadUsers(deps.db, rows.map((r) => r.owner_id)).catch(() => new Map<string, UserRow>());
  await Promise.all(rows.map(async (r) => {
    let sent = false;
    // SOS щойно скасовано, людина вже не Наглядач або рядок забрала інша спроба — ні надсилати, ні записувати нічого.
    let dropped = false;
    const ready = async () => {
      if (await stillMine(deps, r)) return true;
      dropped = true;
      return false;
    };
    try {
      const base = r.kind === "sos" || r.kind === "alert"
        ? guardianMessage(r.kind, at(owners.get(r.owner_id)), r.expected_return)
        : OWNER_PROMPTS[r.kind];
      const msg: PushMessage = { title: base.title, body: base.body, data: { ...base.data, hike_id: r.hike_id } };
      sent = await inTime(
        r.channel === "push" ? pushTo(deps, r.recipient_id, msg, true, null, ready) : telegramTo(deps, [r.recipient_id], `${msg.title}\n${msg.body}`, ready),
      );
    } catch {
      // Необроблена помилка одного рядка не може зірвати надсилання решти.
    }
    if (dropped) return;
    if (sent) health.accepted += 1;
    else health.not_accepted += 1;
    try {
      const { error } = await deps.db.rpc("guardian_outbox_result", { p_id: r.id, p_attempt: r.attempt, p_ok: sent, p_now: now.toISOString() });
      if (error) throw error;
    } catch (error) {
      logProviderFailure("error", "[v1-guardian] outbox result failed", error);
      // Рядок звільниться сам; дубль кращий за втрачену тривогу.
      health.result_failures += 1;
    }
  }));
  if (health.result_failures) console.error("[v1-guardian] outbox result failures", { count: health.result_failures });
  return health;
}

/** Чи прийняв хоч один сервіс SOS цього циклу — зараз або під час попередніх спроб. */
async function sosDispatch(deps: GuardianDeps, h: HikeRow, guardianIds: string[]): Promise<SosDispatch> {
  if (guardianIds.length === 0) return "no_guardians";
  const { data, error } = await deps.db.from("guardian_outbox").select("recipient_id")
    .eq("hike_id", h.id).eq("kind", "sos").eq("sos_revision", h.sos_revision).eq("status", "sent").limit(20);
  if (error) return "unconfirmed";
  return ((data ?? []) as Array<{ recipient_id: string }>).some((r) => guardianIds.includes(r.recipient_id)) ? "provider_accepted" : "unconfirmed";
}

// ─── Походи ────────────────────────────────────────────────────────────────

export interface HikeRow {
  id: string;
  owner_id: string;
  client_id?: string | null;
  status: HikeStatus;
  route: Array<{ lat: number; lng: number; label: string }>;
  started_at: string;
  expected_return: string;
  last_lat: number | null;
  last_lng: number | null;
  last_accuracy: number | null;
  last_at: string | null;
  last_signal_at: string | null;
  battery: number | null;
  gps_issue_at: string | null;
  check_sent_at: string | null;
  alert_sent_at: string | null;
  sos_at: string | null;
  sos_revision: number;
  closed_at: string | null;
  track_seq?: number | null;
  clock_offset_s?: number | null;
}

const HIKE_COLS =
  "id, owner_id, client_id, status, route, started_at, expected_return, last_lat, last_lng, last_accuracy, last_at, last_signal_at, battery, gps_issue_at, check_sent_at, alert_sent_at, sos_at, sos_revision, closed_at, track_seq, clock_offset_s";

async function loadHike(db: GuardianDb, id: string): Promise<HikeRow | null> {
  const { data, error } = await db.from("hikes").select(HIKE_COLS).eq("id", id).maybeSingle();
  if (error) dbFail("hikes select", error);
  return (data as HikeRow | null) ?? null;
}

async function openHikeOf(db: GuardianDb, ownerId: string): Promise<HikeRow | null> {
  const { data, error } = await db.from("hikes").select(HIKE_COLS).eq("owner_id", ownerId).neq("status", "closed").maybeSingle();
  if (error) dbFail("hikes select", error);
  return (data as HikeRow | null) ?? null;
}

async function hikeGuardianIds(db: GuardianDb, hikeId: string): Promise<string[]> {
  const { data, error } = await db.from("hike_guardians").select("guardian_id").eq("hike_id", hikeId);
  if (error) dbFail("hike_guardians select", error);
  return ((data ?? []) as Array<{ guardian_id: string }>).map((r) => r.guardian_id);
}

/** Мій похід — і для дій: лише власник, лише незакритий. */
async function myOpenHike(db: GuardianDb, me: string, hikeId: unknown): Promise<HikeRow> {
  if (typeof hikeId !== "string" || !UUID_RE.test(hikeId)) throw bad("hike_id — ідентифікатор походу");
  const h = await loadHike(db, hikeId);
  if (!h || h.owner_id !== me) throw new HttpError(404, "hike_not_found", "Похід не знайдено");
  if (h.status === "closed") throw new HttpError(409, "hike_closed", "Похід уже завершено");
  return h;
}

const STATUS_LABEL: Record<HikeStatus, string> = {
  active: "У поході",
  check: "Питаємо «Все добре?»",
  alert: "Не відповідає на «Все добре?»",
  sos: "SOS",
  closed: "Вдома",
};

interface ActionButton {
  id: string;
  label: string;
  style: "primary" | "secondary" | "danger";
}

/** Кнопки грибника для стану походу (Thin Client). */
export function ownerActions(status: HikeStatus): ActionButton[] {
  const extend: ActionButton = { id: "extend", label: "Продовжити на годину", style: "secondary" };
  const finish: ActionButton = { id: "finish", label: "Я вдома", style: "primary" };
  switch (status) {
    case "active":
      return [extend, finish];
    case "check":
    case "alert":
      return [{ id: "ok", label: "Так, все добре", style: "primary" }, extend, { ...finish, style: "secondary" }];
    case "sos":
      return [{ id: "sos_cancel", label: "Скасувати SOS", style: "danger" }, { ...finish, style: "secondary" }];
    case "closed":
      return [];
  }
}

function ownerView(h: HikeRow, guardians: Map<string, UserRow>, guardianIds: string[], now: Date, dispatch?: SosDispatch) {
  const back = kyivWhen(h.expected_return, now);
  return {
    id: h.id,
    status: h.status,
    status_label: STATUS_LABEL[h.status],
    // Телефон упізнає свій похід, якщо відповідь на старт загубилась.
    client_id: h.client_id ?? null,
    sos_revision: h.sos_revision,
    // Після перезапуску застосунок продовжує нумерацію пакетів місця звідси.
    track_seq: h.track_seq ?? null,
    sos_at: h.sos_at,
    ...(dispatch ? { sos_dispatch: dispatch } : {}),
    // Наглядач міг відмовитись уже під час походу — тоді тривогу надіслати нікому.
    guardian_missing: h.status !== "closed" && guardianIds.length === 0,
    detail_label: h.status === "active"
      ? `Повернення до ${back}`
      : h.status === "check"
      ? `Час повернення настав. Без відповіді за ${CHECK_ANSWER_MIN} хв спробуємо сповістити Наглядача`
      : h.status === "alert"
      ? "Тривога активна. Відповідайте, якщо все гаразд"
      : h.status === "sos"
      ? "SOS активний. Отримання Наглядачем не підтверджено"
      : null,
    ask_ok: h.status === "check" || h.status === "alert",
    started_at: h.started_at,
    expected_return: h.expected_return,
    expected_return_label: back,
    guardians: guardianIds.map((id) => person(guardians.get(id), id)),
    last_signal_label: agoLabel(h.last_signal_at, now),
    actions: ownerActions(h.status),
  };
}

function coordsLabel(lat: number, lng: number): string {
  return `${lat.toFixed(5)}, ${lng.toFixed(5)}`;
}

/** Що бачить Наглядач у картці грибника (без маршруту й треку — вони в `?hike=`). */
function watchedSummary(h: HikeRow, owner: UserRow | undefined, now: Date) {
  const silentMin = h.last_signal_at ? (now.getTime() - new Date(h.last_signal_at).getTime()) / 60000 : null;
  const gpsIssue = h.gps_issue_at !== null && now.getTime() - new Date(h.gps_issue_at).getTime() < 30 * 60000;
  const back = kyivWhen(h.expected_return, now);
  return {
    hike_id: h.id,
    owner: person(owner, h.owner_id),
    status: h.status,
    status_label: STATUS_LABEL[h.status],
    detail_label: h.status === "active" || h.status === "check" ? `Повернення до ${back}` : h.status === "alert"
      ? `Мав(ла) повернутися о ${back} і не відповідає`
      : h.status === "sos"
      ? "Натиснуто SOS"
      : null,
    alarm: h.status === "alert" || h.status === "sos",
    expected_return: h.expected_return,
    battery: h.battery,
    battery_label: h.battery === null ? null : `Батарея ${h.battery} %`,
    last_signal_at: h.last_signal_at,
    last_signal_label: h.last_signal_at === null ? "Ще немає сигналу" : `Останній сигнал ${agoLabel(h.last_signal_at, now)}`,
    no_signal: silentMin !== null && silentMin >= NO_SIGNAL_MIN,
    gps_issue_label: gpsIssue ? "Можливі збої GPS — місце може бути неточним" : null,
    last: h.last_lat === null || h.last_lng === null
      ? null
      : { lat: h.last_lat, lng: h.last_lng, accuracy: h.last_accuracy, at: h.last_at },
  };
}

// ─── GET ───────────────────────────────────────────────────────────────────

async function overview(deps: GuardianDeps, me: UserRow, now: Date) {
  const db = deps.db;
  const [{ data: mine, error: e1 }, { data: asked, error: e2 }, { data: hg, error: e3 }] = await Promise.all([
    db.from("guardian_links").select("guardian_id, status, created_at").eq("owner_id", me.id),
    db.from("guardian_links").select("owner_id, status, created_at").eq("guardian_id", me.id),
    db.from("hike_guardians").select("hike_id").eq("guardian_id", me.id),
  ]);
  if (e1) dbFail("guardian_links select", e1);
  if (e2) dbFail("guardian_links select", e2);
  if (e3) dbFail("hike_guardians select", e3);
  const myLinks = (mine ?? []) as Array<{ guardian_id: string; status: string }>;
  const askedLinks = (asked ?? []) as Array<{ owner_id: string; status: string }>;
  const watchedIds = ((hg ?? []) as Array<{ hike_id: string }>).map((r) => r.hike_id);

  const hike = await openHikeOf(db, me.id);
  const hikeGuards = hike ? await hikeGuardianIds(db, hike.id) : [];

  let watchedHikes: HikeRow[] = [];
  if (watchedIds.length > 0) {
    const { data, error } = await db.from("hikes").select(HIKE_COLS).in("id", watchedIds).neq("status", "closed");
    if (error) dbFail("hikes select", error);
    watchedHikes = (data ?? []) as HikeRow[];
  }

  const users = await loadUsers(db, [
    ...myLinks.map((l) => l.guardian_id),
    ...askedLinks.map((l) => l.owner_id),
    ...hikeGuards,
    ...watchedHikes.map((h) => h.owner_id),
  ]);

  // The safety dashboard must remain available if the optional billing check fails.
  let max = FREE_GUARDIANS;
  try {
    if (await deps.hasGuardians3?.(me.id)) max = PRO_GUARDIANS;
  } catch {
    // Fail closed for new paid capacity, not for viewing an existing hike.
  }
  let telegram = { available: false, linked: false };
  if (deps.telegramBot) {
    const { data, error } = await db.from("guardian_telegram").select("user_id").eq("user_id", me.id).maybeSingle();
    if (error) dbFail("guardian_telegram select", error);
    telegram = { available: true, linked: data !== null };
  }

  // Канал перевіряємо лише в тих, хто погодився, і в себе, якщо я чийсь Наглядач.
  const accepted = myLinks.filter((l) => l.status === "accepted").map((l) => l.guardian_id);
  const iWatch = askedLinks.some((l) => l.status === "accepted");
  const reach = await reachable(deps, iWatch ? [...accepted, me.id] : accepted);
  // Каналів немає в самого сервера — не звинувачуємо телефон друга.
  const serverOff = !deps.send && !deps.telegram ? "сервіс сповіщень зараз не працює" : null;
  const alerts = (id: string) => {
    const ready = reach ? reach.has(id) : null;
    return {
      alerts_ready: ready,
      alerts_label: ready === false ? `Тривога не дійде: ${serverOff ?? "у друга вимкнені сповіщення. Попросіть їх увімкнути"}` : null,
    };
  };

  return {
    guardians: myLinks.map((l) => ({
      ...person(users.get(l.guardian_id), l.guardian_id),
      ...(l.status === "accepted"
        ? alerts(l.guardian_id)
        : { alerts_ready: null, alerts_label: null }),
      status: l.status,
      status_label: l.status === "accepted" ? "Наглядач" : "Чекаємо згоди",
      actions: [{ id: "remove", label: l.status === "accepted" ? "Прибрати з Наглядачів" : "Скасувати прохання", style: "secondary" }],
    })),
    invites: askedLinks.filter((l) => l.status === "pending").map((l) => {
      const u = users.get(l.owner_id);
      return {
        ...person(u, l.owner_id),
        label: `${at(u)} просить вас бути Наглядачем: бачити похід, поки він триває, і отримувати тривоги`,
        actions: [
          { id: "accept_invite", label: "Так, буду", style: "primary" },
          { id: "decline_invite", label: "Ні", style: "secondary" },
        ],
      };
    }),
    watching: askedLinks.filter((l) => l.status === "accepted").map((l) => ({
      ...person(users.get(l.owner_id), l.owner_id),
      actions: [{ id: "resign", label: "Більше не бути Наглядачем", style: "secondary" }],
    })),
    hike: hike ? ownerView(hike, users, hikeGuards, now) : null,
    watched: watchedHikes
      .map((h) => watchedSummary(h, users.get(h.owner_id), now))
      .sort((a, b) => Number(b.alarm) - Number(a.alarm)),
    limits: {
      max_guardians_per_hike: max,
      label: max === FREE_GUARDIANS ? "1 Наглядач у поході · до 3 — у Pro" : `До ${max} Наглядачів у поході`,
    },
    telegram,
    // Стан моїх власних сповіщень — лише коли від них залежить чиясь безпека.
    my_alerts: iWatch
      ? {
        ready: reach ? reach.has(me.id) : null,
        label: reach && !reach.has(me.id) ? `Тривоги до вас не дійдуть: ${serverOff ?? "на цьому акаунті вимкнені сповіщення. Увімкнути: Профіль → Налаштування → Сповіщення й дозволи"}` : null,
        actions: [{ id: "test_alert", label: "Перевірити сповіщення", style: "secondary" }],
      }
      : null,
  };
}

interface TrackRow {
  lat: number;
  lng: number;
  accuracy: number | null;
  low_accuracy: boolean;
  recorded_at: string;
}
const TRACK_PAGE = 1000;
const TRACK_PAGES = 20;

async function hikeDetail(deps: GuardianDeps, me: UserRow, hikeId: string, sinceRaw: string | null, now: Date) {
  if (!UUID_RE.test(hikeId)) throw bad("hike — ідентифікатор походу");
  let h = await loadHike(deps.db, hikeId);
  // Не власник і не Наглядач незакритого походу — для нього походу немає (B4.9).
  let guards = h ? await hikeGuardianIds(deps.db, h.id) : [];
  const isOwner = h?.owner_id === me.id;
  if (!h || (!isOwner && (h.status === "closed" || !guards.includes(me.id)))) {
    throw new HttpError(404, "hike_not_found", "Похід не знайдено або вже завершено");
  }
  let since: Date | null = null;
  if (sinceRaw) {
    since = new Date(sinceRaw);
    if (Number.isNaN(since.getTime())) throw bad("since — час ISO 8601");
  }
  // PostgREST віддає щонайбільше 1000 рядків за запит — читаємо сторінками до найсвіжішої точки.
  const points: TrackRow[] = [];
  let after = since?.toISOString() ?? null;
  for (let page = 0; h.status !== "closed" && page < TRACK_PAGES; page++) {
    let q = deps.db.from("hike_points").select("lat, lng, accuracy, low_accuracy, recorded_at").eq("hike_id", h.id);
    if (after) q = q.gt("recorded_at", after);
    const { data, error } = await q.order("recorded_at").limit(TRACK_PAGE);
    if (error) dbFail("hike_points select", error);
    const rows = (data ?? []) as TrackRow[];
    points.push(...rows);
    if (rows.length < TRACK_PAGE) break;
    after = rows[rows.length - 1].recorded_at;
  }
  // If the hike closed or the Guardian was removed while paging live points, do
  // not return an already closed track or stale location after the authorization changed.
  if (h.status !== "closed") {
    const fresh = await loadHike(deps.db,h.id);
    if (!fresh || fresh.owner_id !== h.owner_id) throw new HttpError(404,"hike_not_found","Похід не знайдено або вже завершено");
    if (!isOwner) {
      guards=await hikeGuardianIds(deps.db,h.id);
      if (fresh.status==="closed"||!guards.includes(me.id)) throw new HttpError(404,"hike_not_found","Похід не знайдено або вже завершено");
    } else if (fresh.status==="closed") {
      points.length=0;
    }
    h=fresh;
  }
  const users = await loadUsers(deps.db, [h.owner_id, ...guards]);
  const owner = users.get(h.owner_id);
  const summary = watchedSummary(h, owner, now);
  const last = summary.last;
  const who = owner?.name ? `${owner.name} (${at(owner)})` : at(owner);
  return {
    hike: {
      ...summary,
      is_owner: isOwner,
      route: h.route,
      track: points
        .map((p) => ({ lat: p.lat, lng: p.lng, accuracy: p.accuracy, low_accuracy: p.low_accuracy, t: p.recorded_at })),
      guardians: guards.map((id) => person(users.get(id), id)),
      // «Передати рятувальникам» (§22.2): координати великими цифрами й готовий текст SMS на 112 —
      // без посилань.
      rescue: last === null ? null : {
        coords_label: coordsLabel(last.lat, last.lng),
        at_label: last.at ? `Останнє місце о ${kyivWhen(last.at, now)}` : null,
        sms_text: `Потрібна допомога: грибник ${who} у лісі. Останнє місце: ${coordsLabel(last.lat, last.lng)}` +
          `${last.at ? ` о ${kyivWhen(last.at, now)}` : ""}` +
          `${last.accuracy ? ` (точність ~${Math.round(last.accuracy)} м)` : ""}. Мав(ла) повернутися о ${kyivWhen(h.expected_return, now)}.`,
        call_label: "Подзвонити 112",
      },
      server_time: now.toISOString(),
    },
  };
}

// ─── POST: Наглядачі ───────────────────────────────────────────────────────

function targetId(b: Record<string, unknown>): string {
  if (typeof b.user_id !== "string" || !UUID_RE.test(b.user_id)) throw new HttpError(400, "invalid_user_id", "user_id — ідентифікатор користувача");
  return b.user_id.toLowerCase();
}

async function invite(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, now: Date) {
  const g = targetId(b);
  if (g === me.id) throw new HttpError(422, "invalid_target", "Не можна бути Наглядачем собі");
  if (!(await areFriends(deps.db, me.id, g))) {
    throw new HttpError(403, "not_friends", "Наглядача обирають серед друзів — спершу додайте в друзі");
  }
  const { data: existing, error } = await deps.db.from("guardian_links").select("guardian_id, status").eq("owner_id", me.id);
  if (error) dbFail("guardian_links select", error);
  const rows = (existing ?? []) as Array<{ guardian_id: string; status: string }>;
  const already = rows.find((r) => r.guardian_id === g);
  if (already) return { status: already.status, done_label: already.status === "accepted" ? "Уже ваш Наглядач" : "Прохання вже надіслано" };
  if (rows.length >= MAX_LINKS) throw new HttpError(409, "guardians_limit", `До ${MAX_LINKS} Наглядачів`);
  const { error: e2 } = await deps.db.from("guardian_links").insert({ owner_id: me.id, guardian_id: g, status: "pending", created_at: now.toISOString() });
  if (e2) dbFail("guardian_links insert", e2);
  await pushTo(deps, g, {
    title: "Прохання бути Наглядачем",
    body: `${at(me)} просить вас бути Наглядачем у поході`,
    data: { type: "guardian_invite" },
  }, false);
  return { status: "pending", done_label: "Прохання надіслано" };
}

async function answerInvite(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, accept: boolean, now: Date) {
  const owner = targetId(b);
  const { data, error } = await deps.db.from("guardian_links").select("status").eq("owner_id", owner).eq("guardian_id", me.id).maybeSingle();
  if (error) dbFail("guardian_links select", error);
  if (!data || (data as { status: string }).status !== "pending") throw new HttpError(409, "no_invite", "Прохання немає");
  if (!accept) {
    const { error: e } = await deps.db.from("guardian_links").delete().eq("owner_id", owner).eq("guardian_id", me.id);
    if (e) dbFail("guardian_links delete", e);
    return { status: "none", done_label: "Відхилено" };
  }
  const { error: e } = await deps.db.from("guardian_links").update({ status: "accepted", responded_at: now.toISOString() })
    .eq("owner_id", owner).eq("guardian_id", me.id);
  if (e) dbFail("guardian_links update", e);
  await pushTo(deps, owner, { title: "Новий Наглядач", body: `${at(me)} тепер ваш Наглядач`, data: { type: "guardian_accepted" } }, false);
  return { status: "accepted", done_label: "Тепер ви Наглядач" };
}

async function unlink(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, asOwner: boolean, now: Date) {
  const other = targetId(b);
  const [owner, guardian] = asOwner ? [me.id, other] : [other, me.id];
  const { error } = await deps.db.from("guardian_links").delete().eq("owner_id", owner).eq("guardian_id", guardian);
  if (error) dbFail("guardian_links delete", error);
  // Наглядач відмовився під час походу — власник має дізнатися одразу (рядок створив тригер).
  const hike = await openHikeOf(deps.db, owner);
  if (hike) await dispatchOutbox(deps, now, hike.id);
  return { status: "none", done_label: asOwner ? "Прибрано з Наглядачів" : "Ви більше не Наглядач" };
}

// ─── POST: похід ───────────────────────────────────────────────────────────

function num(v: unknown, min: number, max: number): number | null {
  return typeof v === "number" && Number.isFinite(v) && v >= min && v <= max ? v : null;
}

export function validateRoute(raw: unknown): Array<{ lat: number; lng: number; label: string }> {
  if (!Array.isArray(raw) || raw.length === 0) {
    throw new HttpError(422, "route_required", "Без маршруту похід не почати: додайте хоча б точку старту");
  }
  if (raw.length > MAX_ROUTE_POINTS) throw bad(`Маршрут — до ${MAX_ROUTE_POINTS} точок`);
  return raw.map((p, i) => {
    const o = (p ?? {}) as Record<string, unknown>;
    const lat = num(o.lat, -90, 90), lng = num(o.lng, -180, 180);
    if (lat === null || lng === null) throw bad(`Точка маршруту ${i + 1}: потрібні lat і lng`);
    // deno-lint-ignore no-control-regex
    const label = typeof o.label === "string" ? o.label.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 40) : "";
    return { lat, lng, label: label || (i === 0 ? "Старт" : `Точка ${i}`) };
  });
}

const guardianNotAccepted = () =>
  new HttpError(403, "guardian_not_accepted", "Наглядач ще не погодився — попросіть друга підтвердити в застосунку");

/** Похід цього старту вже є (загубилась лише відповідь) — він самий, хай там скільки часу минуло. */
async function startedBefore(deps: GuardianDeps, me: UserRow, open: HikeRow | null, clientId: string | null, now: Date) {
  if (!open || !clientId || open.client_id !== clientId) return null;
  const guards = await hikeGuardianIds(deps.db, open.id);
  return { hike: ownerView(open, await loadUsers(deps.db, guards), guards, now) };
}

const startClientId = (b: Record<string, unknown>) =>
  typeof b.client_id === "string" && b.client_id.length > 0 && b.client_id.length <= 64 ? b.client_id : null;

/**
 * Людина передумала, а відповіді на старт не було. Закриваємо похід, якщо він уже є; якщо запит на старт ще в
 * дорозі — після цього він похід не створить.
 */
async function cancelStart(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, now: Date) {
  const clientId = startClientId(b);
  if (!clientId) throw bad("client_id — ідентифікатор старту");
  const { data, error } = await deps.db.rpc("cancel_hike_start", { p_owner: me.id, p_client_id: clientId, p_now: now.toISOString() });
  if (error) dbFail("cancel_hike_start", error);
  if (typeof data === "string") {
    // Наглядач уже міг отримати «вирушає в ліс».
    const h = await loadHike(deps.db, data);
    if (h) await notifyGuardians(deps, h, me, "finish");
  }
  return { hike: null, done_label: "Похід скасовано" };
}

async function start(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, now: Date) {
  const clientId = startClientId(b);
  // Найперше: повтор може прийти, коли час повернення вже близько або минув.
  const open = await openHikeOf(deps.db, me.id);
  const same = await startedBefore(deps, me, open, clientId, now);
  if (same) return same;
  const route = validateRoute(b.route);
  const ret = typeof b.expected_return === "string" ? new Date(b.expected_return) : null;
  if (!ret || Number.isNaN(ret.getTime())) throw bad("expected_return — час повернення (ISO 8601)");
  if (ret.getTime() < now.getTime() + MIN_RETURN_MIN * 60000) throw bad(`Час повернення — щонайменше через ${MIN_RETURN_MIN} хв`);
  if (ret.getTime() > now.getTime() + MAX_RETURN_H * 3600000) throw bad(`Час повернення — не пізніше ніж через ${MAX_RETURN_H} год`);
  const ids = Array.isArray(b.guardian_ids) ? [...new Set(b.guardian_ids.map(String).map((s) => s.toLowerCase()))] : [];
  if (ids.length === 0) throw new HttpError(422, "guardian_required", "Оберіть Наглядача з друзів");
  if (ids.some((id) => !UUID_RE.test(id))) throw bad("guardian_ids — ідентифікатори друзів");
  if (open) {
    throw new HttpError(409, "hike_already_active", "Попередній похід ще не завершено — натисніть «Я вдома»");
  }

  if (ids.length > FREE_GUARDIANS &&
      (ids.length > PRO_GUARDIANS || !(await deps.hasGuardians3?.(me.id)))) {
    throw new HttpError(403, "pro_required", `Безкоштовно — ${FREE_GUARDIANS} Наглядач у поході. До ${PRO_GUARDIANS} — у Pro`);
  }

  const { data: links, error } = await deps.db.from("guardian_links").select("guardian_id, status").eq("owner_id", me.id).in("guardian_id", ids);
  if (error) dbFail("guardian_links select", error);
  const accepted = new Set(((links ?? []) as Array<{ guardian_id: string; status: string }>).filter((l) => l.status === "accepted").map((l) => l.guardian_id));
  if (ids.some((id) => !accepted.has(id))) {
    throw guardianNotAccepted();
  }

  // Похід і Наглядачі — одна транзакція: похід без Наглядача не лишається навіть після збою.
  const { data: created, error: e2 } = await deps.db.rpc("hike_start", {
    p_owner: me.id,
    p_client_id: clientId,
    p_route: route,
    p_started: now.toISOString(),
    p_expected_return: ret.toISOString(),
    // Перед стартом пройдено чек-лист (трофей «Готовий до лісу»).
    p_checklist_done: b.checklist_done === true,
    p_guardians: ids,
  });
  const failure = e2 as { code?: string; message?: string } | null;
  if (failure?.code === "23505") {
    // Повтор того самого старту наздогнав перший запит — похід уже створено.
    const first = await startedBefore(deps, me, await openHikeOf(deps.db, me.id), clientId, now);
    if (first) return first;
    throw new HttpError(409, "hike_already_active", "Попередній похід ще не завершено — натисніть «Я вдома»");
  }
  if (failure?.message?.includes("guardian_not_accepted")) throw guardianNotAccepted();
  if (failure?.message?.includes("start_cancelled")) throw new HttpError(409, "start_cancelled", "Цей похід скасовано");
  if (failure?.message === "pro_required") throw new HttpError(403, "pro_required", "До 3 Наглядачів доступно у Pro.");
  if (e2 || !created) dbFail("hike_start", e2);
  const hike = created as HikeRow;
  await notifyGuardians(deps, hike, me, "start");
  return { hike: ownerView(hike, await loadUsers(deps.db, ids), ids, now) };
}

interface InPoint {
  lat: number;
  lng: number;
  accuracy: number | null;
  recorded_at: string;
  low_accuracy: boolean;
}

/** Час найновішої точки пакета за годинником телефону; точок немає або час нечитабельний — `null`. */
function newestPoint(raw: unknown): { ms: number; lat: unknown; lng: unknown } | null {
  if (!Array.isArray(raw)) return null;
  let best: { ms: number; lat: unknown; lng: unknown } | null = null;
  for (const p of raw.slice(0, MAX_TRACK_BATCH)) {
    const ms = typeof p?.t === "string" ? new Date(p.t).getTime() : NaN;
    if (Number.isFinite(ms) && (!best || ms > best.ms)) best = { ms, lat: p.lat, lng: p.lng };
  }
  return best;
}

/** Остання точка пакета: нова версія шле їх у порядку запису, і саме її вік каже `newest_age_s`. */
function lastPoint(raw: unknown): { ms: number; lat: unknown; lng: unknown } | null {
  const p = Array.isArray(raw) ? raw[raw.length - 1] : null, ms = new Date(p?.t).getTime();
  return p && Number.isFinite(ms) ? { ms, lat: p.lat, lng: p.lng } : null;
}

/**
 * Час пішов назад — між точками перевели годинник телефону (і застосунок не міг виправити час сам). [offsetS] — зсув
 * останньої точки. Давніші мають той зсув, з яким похід ішов досі ([knownS]), — їхній час лишається первісним; якщо він
 * не підходить — закінчуються перед новішими. Повертає точки за шкалою останньої.
 */
function alignPoints(raw: unknown, offsetS: number, knownS: number | null): unknown {
  if (!Array.isArray(raw)) return raw;
  const out = raw.slice();
  let off = offsetS * 1000;
  for (let i = raw.length - 2; i >= 0; i--) {
    const ms = new Date(raw[i]?.t).getTime(), next = new Date(raw[i + 1]?.t).getTime();
    if (ms - next > CLOCK_TOLERANCE_MS) {
      const before = next - off;
      off = knownS !== null && ms - knownS * 1000 < before ? knownS * 1000 : ms - before + 1000;
    }
    if (off !== offsetS * 1000 && Number.isFinite(ms)) out[i] = { ...raw[i], t: new Date(ms - off + offsetS * 1000).toISOString() };
  }
  return out;
}

/** Перша точка після останнього переведення годинника всередині пакета; не переводили — `-1`. */
function clockStep(raw: unknown): number {
  if (!Array.isArray(raw)) return -1;
  for (let i = raw.length - 1; i > 0; i--) {
    if (new Date(raw[i - 1]?.t).getTime() - new Date(raw[i]?.t).getTime() > CLOCK_TOLERANCE_MS) return i;
  }
  return -1;
}

/**
 * Час точок — із майбутнього, а скільки їм насправді, телефон не знає (перезавантажили). Не видаємо їх за щойно
 * отримані: перша точка — не раніше за попереднє відоме місце, решта — через ті самі проміжки.
 */
function unprovenOffset(raw: unknown, newestMs: number, afterMs: number, now: Date): number {
  const first = Array.isArray(raw) ? new Date(raw[0]?.t).getTime() : NaN;
  const least = Math.ceil((newestMs - now.getTime()) / 1000);
  return Number.isFinite(first) ? Math.max(least, Math.ceil((first - afterMs) / 1000)) : least;
}

/**
 * На скільки секунд годинник телефону поспішає. Значення зберігається з походом, тож той самий вимір, надісланий
 * удруге, отримує той самий час, а не «щойно». [ageS] — скільки тому телефон отримав найновішу точку (нова версія
 * застосунку); без нього точний час невідомий, і ми виправляємо лише очевидне.
 */
export function clockOffset(newestMs: number, now: Date, ageS: number | null, stored: number | null, legacy = false): number {
  const limit = CLOCK_TOLERANCE_MS / 1000;
  const seen = Math.round((newestMs - now.getTime()) / 1000) + (ageS ?? 0);
  if (stored !== null && Math.abs(seen - stored) <= limit) return stored;
  if (ageS !== null) return Math.abs(seen) <= limit ? 0 : seen;
  // Точка не може бути з майбутнього: зсуваємо весь пакет, а не губимо місце людини.
  if (seen > (stored ?? 0) + limit) return seen;
  // Стара версія: годинник могли щойно виправити. Інакше це пакет, що запізнився, — його час уже відомий.
  if (legacy && Math.abs(seen) <= limit) return 0;
  return stored ?? 0;
}

/** [offsetS] — на скільки годинник телефону поспішає ([clockOffset]). */
export function validatePoints(raw: unknown, startedAt: Date, offsetS = 0): InPoint[] {
  if (!Array.isArray(raw)) throw bad("points — масив точок");
  if (raw.length > MAX_TRACK_BATCH) throw bad(`До ${MAX_TRACK_BATCH} точок за раз`);
  const times = raw.map((p) => typeof p?.t === "string" ? new Date(p.t).getTime() : NaN);
  const out: InPoint[] = [];
  for (const [i, p] of raw.entries()) {
    const o = (p ?? {}) as Record<string, unknown>;
    const lat = num(o.lat, -90, 90), lng = num(o.lng, -180, 180);
    if (lat === null || lng === null || !Number.isFinite(times[i])) throw bad("Точка треку: lat, lng, t");
    const t = new Date(times[i] - offsetS * 1000);
    // Точки до старту відкидаємо мовчки.
    if (t.getTime() < startedAt.getTime() - 5 * 60000) continue;
    const acc = num(o.acc, 0, 100000);
    out.push({ lat, lng, accuracy: acc, recorded_at: t.toISOString(), low_accuracy: acc !== null && acc > LOW_ACCURACY_M });
  }
  return out.sort((a, b) => a.recorded_at.localeCompare(b.recorded_at));
}

/**
 * Де телефон зараз (`here`): людина могла просто сидіти, і нових точок треку немає, а місце — свіже. `t` — час самого
 * виміру: за ним той самий вимір, надісланий ще раз, лишається тим самим. У трек не пишемо. Хибне або неточне —
 * ігноруємо, а не відмовляємо: трек важливіший.
 */
function herePoint(raw: unknown): { ms: number; ageS: number; raw: Record<string, unknown> } | null {
  const o = (raw ?? {}) as Record<string, unknown>;
  const ageS = num(o.age_s, 0, 7 * 86400), ms = typeof o.t === "string" ? new Date(o.t).getTime() : NaN;
  const fine = num(o.lat, -90, 90) !== null && num(o.lng, -180, 180) !== null && num(o.acc, 0, LOW_ACCURACY_M) !== null;
  return fine && ageS !== null && Number.isFinite(ms) ? { ms, ageS, raw: o } : null;
}

/**
 * Чи саме цю точку вже записано з годинником [offsetS]. Самих координат мало: людина могла повернутись на те саме
 * місце. Дізнатися не вдалося — вважаємо новою: місце важливіше.
 */
async function pointKnown(db: GuardianDb, hikeId: string, p: { ms: number; lat: unknown; lng: unknown }, offsetS: number): Promise<boolean> {
  const { data, error } = await db.from("hike_points").select("recorded_at")
    .eq("hike_id", hikeId).eq("recorded_at", new Date(p.ms - offsetS * 1000).toISOString())
    .eq("lat", p.lat as number).eq("lng", p.lng as number).limit(1);
  return !error && Array.isArray(data) && data.length > 0;
}

async function track(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, now: Date) {
  const h = await myOpenHike(deps.db, me.id, b.hike_id);
  const started = new Date(h.started_at);
  // Номер пакета (нова версія застосунку): уже врахований або старіший — повтор чи запізнілий, годинника він не уточнює.
  const seq = Number.isSafeInteger(b.seq) && (b.seq as number) > 0 ? b.seq as number : null;
  const known = h.clock_offset_s ?? null;
  const settled = seq !== null && h.track_seq != null && seq <= h.track_seq && known !== null;
  const newest = seq === null ? newestPoint(b.points) : lastPoint(b.points);
  let offset = known;
  let repeated = false;
  if (newest && !settled) {
    const ageS = seq === null ? null : num(b.newest_age_s, 0, 7 * 86400);
    offset = clockOffset(newest.ms, now, ageS, known, seq === null);
    if (seq !== null && ageS === null && offset !== known && newest.ms - now.getTime() > CLOCK_TOLERANCE_MS) {
      offset = unprovenOffset(b.points, newest.ms, Math.max(started.getTime(), h.last_at ? new Date(h.last_at).getTime() : 0), now);
    }
    // Годинник нібито змінився, а саме цю точку вже записано: це повтор пакета, і про годинник він нічого не каже.
    if (known !== null && offset !== known && await pointKnown(deps.db, h.id, newest, known)) {
      offset = known;
      repeated = seq === null; // стара версія: у пакеті немає нічого нового
    }
  }
  let sent = b.points;
  if (seq !== null) {
    // Точку після переведення вже записано — отже, записано й давніші, з їхнім часом: удруге не переписуємо.
    const step = known !== null && offset === known ? clockStep(b.points) : -1;
    const after = step < 0 ? null : lastPoint((b.points as unknown[]).slice(0, step + 1));
    if (after && await pointKnown(deps.db, h.id, after, known!)) sent = (b.points as unknown[]).slice(step);
    sent = alignPoints(sent, offset ?? 0, known);
  }
  const points = validatePoints(repeated ? [] : sent ?? [], started, offset ?? 0);
  const battery = b.battery === undefined || b.battery === null ? null : num(b.battery, 0, 100);
  if (points.length > 0) {
    const { error } = await deps.db.from("hike_points")
      .upsert(points.map((p) => ({ hike_id: h.id, ...p })), { onConflict: "hike_id,recorded_at", ignoreDuplicates: true });
    if (error) dbFail("hike_points upsert", error);
  }
  // «Я тут» без номера пакета не враховуємо: так надсилала лише проміжна версія, і часу виміру там немає.
  const here = seq === null ? null : herePoint(b.here);
  // Той самий вимір, що вже є останнім місцем: його час відомий, хоч би що казав вік (годинник могли перевести).
  const hereKnown = here !== null && known !== null && h.last_at !== null && h.last_lat === here.raw.lat && h.last_lng === here.raw.lng &&
    new Date(h.last_at).getTime() === here.ms - known * 1000;
  const hereOffset = here && !settled && !hereKnown ? clockOffset(here.ms, now, here.ageS, known) : known ?? 0;
  // Місце — найновіше за часом виміру. Чи новіше воно за відоме, вирішує база: паралельний запит міг її вже змінити.
  const limit = now.getTime() + CLOCK_TOLERANCE_MS;
  const place = [...points, ...here ? validatePoints([here.raw], started, hereOffset) : []]
    .filter((p) => !p.low_accuracy && new Date(p.recorded_at).getTime() <= limit)
    .reduce<InPoint | null>((a, p) => !a || p.recorded_at > a.recorded_at ? p : a, null);
  const { data, error } = await deps.db.rpc("hike_track_apply", {
    p_hike: h.id,
    p_seq: seq,
    p_lat: place?.lat ?? null,
    p_lng: place?.lng ?? null,
    p_accuracy: place?.accuracy ?? null,
    p_at: place?.recorded_at ?? null,
    p_offset: repeated ? null : newest ? offset : here ? hereOffset : null,
    p_battery: battery === null ? null : Math.round(battery),
    p_gps_issue: points.some((p) => p.low_accuracy),
    p_now: now.toISOString(),
  });
  if (error) dbFail("hike_track_apply", error);
  const saved = (Array.isArray(data) ? data[0] : data) as HikeRow | null | undefined;
  // Похід завершили, поки йшов цей запит (інший телефон, «Я вдома»), — та сама відповідь, що й для закритого.
  if (!saved) await myOpenHike(deps.db, me.id, h.id);
  const guards = await hikeGuardianIds(deps.db, h.id);
  return { hike: ownerView(saved ?? h, await loadUsers(deps.db, guards), guards, now), accepted: points.length };
}

function sosChanged(): HttpError {
  return new HttpError(409, "sos_changed", "Стан SOS змінився. Оновіть дані походу");
}

async function activeSos(deps: GuardianDeps, h: HikeRow, now: Date) {
  // Повтор від людини — нагода одразу надіслати те, що ще в черзі. Уже прийняте не дублюємо.
  await dispatchOutbox(deps, now, h.id);
  const ids = await hikeGuardianIds(deps.db, h.id);
  return {
    hike: ownerView(h, await loadUsers(deps.db, ids), ids, now, await sosDispatch(deps, h, ids)),
    done_label: "SOS уже активний. Отримання Наглядачем не підтверджено",
  };
}

async function setStatus(deps: GuardianDeps, me: UserRow, b: Record<string, unknown>, action: string, now: Date) {
  const h = await myOpenHike(deps.db, me.id, b.hike_id);
  // Старі клієнти не передають редакцію. Нові повторюють ту саму
  // редакцію до скасування, навіть коли перша відповідь загубилась.
  if ((action === "sos" || action === "sos_cancel") && b.sos_revision !== undefined && b.sos_revision !== h.sos_revision) {
    throw sosChanged();
  }
  const wasAlarm = h.status === "alert" || h.status === "sos";
  let patch: Record<string, unknown>;
  let ev: GuardianEvent | null = null;
  let done: string;
  switch (action) {
    case "ok": {
      // «Так, все добре» — спитаємо ще раз за 30 хв, якщо не повернеться.
      const next = new Date(Math.max(new Date(h.expected_return).getTime(), now.getTime()) + (h.status === "active" ? 0 : OK_SNOOZE_MIN * 60000));
      patch = { status: h.status === "sos" ? "sos" : "active", expected_return: next.toISOString(), check_sent_at: null, alert_sent_at: null };
      ev = h.status === "alert" ? "ok" : null;
      done = `Добре! Спитаємо ще раз о ${kyivTime(next)}`;
      break;
    }
    case "extend": {
      const next = new Date(Math.max(new Date(h.expected_return).getTime(), now.getTime()) + EXTEND_MIN * 60000);
      if (next.getTime() > new Date(h.started_at).getTime() + 2 * MAX_RETURN_H * 3600000) {
        throw new HttpError(409, "extend_limit", "Похід уже дуже довгий — завершіть його й почніть новий");
      }
      patch = { status: h.status === "sos" ? "sos" : "active", expected_return: next.toISOString(), check_sent_at: null, alert_sent_at: null };
      ev = "extend";
      done = `Повернення до ${kyivTime(next)}`;
      break;
    }
    case "sos":
      if (h.status === "sos") return await activeSos(deps, h, now);
      patch = { status: "sos", sos_at: now.toISOString() };
      ev = "sos";
      done = "Сервер прийняв SOS. Отримання Наглядачем не підтверджено";
      break;
    case "sos_cancel":
      if (h.status !== "sos") throw new HttpError(409, "no_sos", "SOS не було");
      patch = { status: new Date(h.expected_return) <= now ? "check" : "active", sos_at: null, sos_revision: h.sos_revision + 1, check_sent_at: new Date(h.expected_return) <= now ? now.toISOString() : null };
      ev = "sos_cancel";
      done = "SOS скасовано";
      break;
    default: // finish
      // used_home_nav — повернулися за допомогою «Додому» (трофей «Своїм слідом»).
      patch = { status: "closed", closed_at: now.toISOString(), closed_reason: "home", used_home_nav: b.used_home_nav === true };
      ev = "finish";
      done = "Гарного відпочинку! Трек видалено з сервера";
  }
  // Лише переможець умовного UPDATE сповіщає. Старі ok/extend
  // не мають перезаписати новий SOS чи відновити скасований.
  let update = deps.db.from("hikes").update(patch).eq("id", h.id).neq("status", "closed");
  if (action !== "finish") {
    update = update.eq("sos_revision", h.sos_revision);
    update = action === "sos" ? update.neq("status", "sos") : update.eq("status", h.status);
  }
  const { data, error } = await update.select(HIKE_COLS).maybeSingle();
  if (error) dbFail("hikes update", error);
  if (!data) {
    const current = await myOpenHike(deps.db, me.id, h.id);
    if (action === "sos" && current.status === "sos" && current.sos_revision === h.sos_revision) {
      return await activeSos(deps, current, now);
    }
    throw sosChanged();
  }
  const updated = data as HikeRow;
  // «Все добре»/продовження під час тривоги — Наглядачам обов'язково; без тривоги «Вдома» теж.
  if (ev === "sos") await dispatchOutbox(deps, now, h.id);
  else if (ev && (ev !== "ok" || wasAlarm)) await notifyGuardians(deps, updated, me, ev);
  const guards = action === "finish" ? [] : await hikeGuardianIds(deps.db, h.id);
  const dispatch = ev === "sos" ? await sosDispatch(deps, updated, guards) : undefined;
  if (dispatch === "no_guardians") done = "Сервер прийняв SOS. У поході немає Наглядачів";
  return { hike: action === "finish" ? null : ownerView(updated, await loadUsers(deps.db, guards), guards, now, dispatch), done_label: done };
}

// ─── Telegram ──────────────────────────────────────────────────────────────

async function sha256(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

function randomCode(): string {
  const b = new Uint8Array(18);
  crypto.getRandomValues(b);
  return btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function telegramLink(deps: GuardianDeps, me: UserRow, now: Date) {
  if (!deps.telegramBot) throw new HttpError(503, "telegram_unavailable", "Telegram поки не підключено");
  const code = (deps.randomCode ?? randomCode)();
  await deps.db.from("telegram_link_codes").delete().eq("user_id", me.id);
  const { error } = await deps.db.from("telegram_link_codes").insert({
    code_hash: await sha256(code), user_id: me.id, expires_at: new Date(now.getTime() + 15 * 60000).toISOString(),
  });
  if (error) dbFail("telegram_link_codes insert", error);
  return {
    url: `https://t.me/${deps.telegramBot.replace(/^@/, "")}?start=${code}`,
    label: "Відкрийте Telegram і натисніть «Start» — бот запам'ятає ваш чат для тривог (без координат)",
    expires_in_min: 15,
  };
}

async function telegramUnlink(deps: GuardianDeps, me: UserRow) {
  const { error } = await deps.db.from("guardian_telegram").delete().eq("user_id", me.id);
  if (error) dbFail("guardian_telegram delete", error);
  return { done_label: "Telegram відключено" };
}

// ─── Обробник ──────────────────────────────────────────────────────────────

export async function handleGuardian(req: Request, deps: GuardianDeps): Promise<Response> {
  assertMethod(req, ["GET", "POST"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-guardian");
  if (isArchivePath(new URL(req.url).pathname)) return await handleArchive(req,user,deps.db);
  const me = await requireMe(deps.db, user);
  const now = deps.now ? deps.now() : new Date();

  if (req.method === "GET") {
    const p = new URL(req.url).searchParams;
    const hike = p.get("hike");
    if (hike !== null) return ok(await hikeDetail(deps, me, hike, p.get("since"), now), req);
    return ok(await overview(deps, me, now), req);
  }

  const body = await readJson(req);
  if (body === null || typeof body !== "object" || Array.isArray(body)) throw new HttpError(400, "invalid_body", "Очікується { action, ... }");
  const b = body as Record<string, unknown>;
  switch (b.action) {
    case "invite":
      return ok(await invite(deps, me, b, now), req);
    case "accept_invite":
      return ok(await answerInvite(deps, me, b, true, now), req);
    case "decline_invite":
      return ok(await answerInvite(deps, me, b, false, now), req);
    case "remove":
      return ok(await unlink(deps, me, b, true, now), req);
    case "resign":
      return ok(await unlink(deps, me, b, false, now), req);
    case "start":
      return ok(await start(deps, me, b, now), req);
    case "cancel_start":
      return ok(await cancelStart(deps, me, b, now), req);
    case "track":
      return ok(await track(deps, me, b, now), req);
    case "ok":
    case "extend":
    case "sos":
    case "sos_cancel":
    case "finish":
      return ok(await setStatus(deps, me, b, b.action, now), req);
    case "test_alert":
      return ok(await testAlert(deps, me, typeof b.token === "string" && b.token.length <= 4096 ? b.token : null), req);
    case "telegram_link":
      return ok(await telegramLink(deps, me, now), req);
    case "telegram_unlink":
      return ok(await telegramUnlink(deps, me), req);
    default:
      throw new HttpError(400, "invalid_action", "Невідома дія");
  }
}

// ─── Розклад (v1-guardian-tick) ────────────────────────────────────────────

export interface TickDeps extends Omit<GuardianDeps, "verify"> {
  serviceKey: string;
}

/** Щохвилини (pg_cron): «Все добре?» у час повернення, тривога за 15 хв без відповіді, автозакриття. */
export async function handleGuardianTick(req: Request, deps: TickDeps): Promise<Response> {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "Лише POST");
  const auth = req.headers.get("Authorization") ?? "";
  if (!deps.serviceKey || auth !== `Bearer ${deps.serviceKey}`) throw new HttpError(401, "unauthorized", "Лише для розкладу");
  const now = deps.now ? deps.now() : new Date();
  let data: unknown;
  let error: unknown;
  try {
    ({ data, error } = await deps.db.rpc("hike_tick", { p_now: now.toISOString() }));
  } catch (failure) {
    // Збій під час транспорту так само не має зупиняти вже заплановані тривоги.
    error = failure || new Error("scheduler unavailable");
  }
  // Тривоги з черги — найперше: ні збій розкладу, ні решта повідомлень їх не затримують.
  const outbox = await dispatchOutbox(deps as unknown as GuardianDeps, now);
  if (error) dbFail("hike_tick", error);
  const events = (data ?? []) as Array<{ hike_id: string; kind: "check" | "alert" | "autoclose"; owner_id: string }>;
  const fullDeps = deps as unknown as GuardianDeps;
  // Розклад кожну подію віддає один раз: збій чи затримка в одному поході не мають забрати «Все добре?» в інших.
  const owners = await loadUsers(deps.db, events.map((e) => e.owner_id)).catch(() => new Map<string, UserRow>());
  await Promise.all(events.map(async (e) => {
    try {
      // «Все добре?» і «Тривога активна» вже в черзі (hikes_enqueue_alarm) — з повторами.
      if (e.kind === "autoclose") {
        const h = await loadHike(deps.db, e.hike_id);
        if (h) await notifyGuardians(fullDeps, h, owners.get(e.owner_id), "autoclose");
      }
    } catch {
      console.error(`[v1-guardian-tick] ${e.kind} failed`);
    }
  }));
  return ok({ events: events.length, outbox }, req);
}

// ─── Telegram webhook (v1-telegram-webhook) ────────────────────────────────

export interface TelegramWebhookDeps {
  db: GuardianDb;
  secret: string;
  telegram: (chatId: number, text: string) => Promise<boolean>;
  now?: () => Date;
}

/** /start <код> — прив'язати чат до акаунта; /stop — відв'язати. Відповідь Telegram — завжди 200. */
export async function handleTelegramWebhook(req: Request, deps: TelegramWebhookDeps): Promise<Response> {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "Лише POST");
  if (!deps.secret || req.headers.get("X-Telegram-Bot-Api-Secret-Token") !== deps.secret) {
    throw new HttpError(401, "unauthorized", "Невірний секрет");
  }
  const update = (await readJson(req)) as { message?: { chat?: { id?: number; type?: string }; text?: string } };
  const chatId = update?.message?.chat?.id;
  const text = (update?.message?.text ?? "").trim();
  if (typeof chatId !== "number" || update.message?.chat?.type !== "private") return ok({ ignored: true }, req);
  const now = deps.now ? deps.now() : new Date();

  if (/^\/stop\b/.test(text)) {
    await deps.db.from("guardian_telegram").delete().eq("chat_id", chatId);
    await deps.telegram(chatId, "Готово: тривоги Наглядача більше не надходитимуть у цей чат.");
    return ok({ unlinked: true }, req);
  }
  const m = /^\/start\s+([A-Za-z0-9_-]{16,64})$/.exec(text);
  if (!m) {
    await deps.telegram(chatId, "Щоб отримувати тривоги Наглядача, відкрийте «Грибний Радар» → «Безпека» → «Отримувати тривоги в Telegram».");
    return ok({ ignored: true }, req);
  }
  const hash = await sha256(m[1]);
  const { data, error } = await deps.db.from("telegram_link_codes").select("user_id, expires_at").eq("code_hash", hash).maybeSingle();
  if (error) dbFail("telegram_link_codes select", error);
  const row = data as { user_id: string; expires_at: string } | null;
  if (!row || new Date(row.expires_at) < now) {
    await deps.telegram(chatId, "Посилання застаріло. Відкрийте застосунок і натисніть «Отримувати тривоги в Telegram» ще раз.");
    return ok({ linked: false }, req);
  }
  await deps.db.from("telegram_link_codes").delete().eq("code_hash", hash);
  await deps.db.from("guardian_telegram").delete().eq("chat_id", chatId);
  const { error: e2 } = await deps.db.from("guardian_telegram")
    .upsert({ user_id: row.user_id, chat_id: chatId, linked_at: now.toISOString() }, { onConflict: "user_id" });
  if (e2) dbFail("guardian_telegram upsert", e2);
  await deps.telegram(chatId, "Готово! Тривоги Наглядача надходитимуть сюди — без координат: місце видно лише в застосунку. Відключити — /stop");
  return ok({ linked: true }, req);
}
