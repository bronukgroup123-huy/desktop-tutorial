import { requestedRegion, pointRegion } from "./region-access.ts";
// ============================================================================
// v1-picks — «Тук-тук» (BACKEND_PLAN B3.0 + B3.1; ADR-002, ADR-018)
//
// POST v1-picks/upload-url  { client_id, content_type, size_bytes }
//   → 200 { data: { upload_url, path, token, expires_at } }
// POST v1-picks             { client_id, path, lat, lng, captured_at, visibility,
//                             species_id, description?, ai_check? }
//   → 201 { data: { id, visibility, status_label, marker_color } }   (повтор → 200)
// GET  v1-picks/map?bbox=&mine=   — точки для карти (B3.3, `picks-map.ts`)
// GET  v1-picks/{id}              — картка точки (B3.3, `picks-map.ts`)
// PATCH v1-picks/{id}  { visibility?, description? } — змінити свою точку (B3.4)
//   → 200 { data: { id, visibility, status_label, marker_color, description } }
// POST v1-picks/deleted  { ids }   — які з власних точок уже видалено (фото на телефоні прибираємо)
// DELETE v1-picks/{id}            — видалити свою точку (soft delete, B3.4) → 200 { data: { deleted: true } }
// GET  v1-picks/species           — список видів для вибору назви (`picks-map.ts`)
// POST v1-picks/{id}/shares · DELETE v1-picks/{id}/shares[/{friend_id}] · GET v1-picks/shared
//                                  — поділитися приватною точкою з другом (B9.4, `pick-shares.ts`)
//
// Потік клієнта: (1) upload-url → (2) PUT файлу за upload_url → (3) створення точки.
// Фото ніколи не передається як base64. `client_id` — ключ ідемпотентності обох кроків.
//
// Безпека фото: клієнт завантажує файл у «чернетку» `<user_id>/<client_id>.<ext>`.
// Сервер перевіряє його, вирізає метадані й записує очищену копію в `picks/<id>.<ext>` —
// теку, куди клієнти писати не можуть, — а чернетку видаляє. Тому повторне завантаження
// за старим посиланням не поверне у фото EXIF і не підмінить знімок після перевірки.
//
// Залежності (db, storage, verify, now) інжектуються — логіка тестується без мережі.
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import {
  assertMethod,
  assertRegistered,
  type AuthUser,
  HttpError,
  loadHomeRegionId,
  ok,
  readJson,
  requireHomeRegion,
  requireLimitedUser,
  type TokenVerifier,
} from "../http.ts";
import { type ExifCheck, type ExifParser, stripImageMetadata, verifyExif } from "../picks/exif.ts";
import { PRIVATE_THUMB_BYTES, privateThumbnail, ThumbnailUnavailable } from "../picks/thumbnail.ts";
import { chooseDisplay, type KnownDisplay, parseForestContour } from "../picks/forest-shift.ts";
import { fuzzOffset, fuzzSeed } from "../picks/fuzz.ts";
import {
  detectImageFormatFromBytes,
  formatFromContentType,
  IMAGE_EXT,
  IMAGE_MIME,
  MAX_PHOTO_BYTES,
} from "../picks/image.ts";
import { type PickPresentation, pickPresentation } from "../picks/presentation.ts";
import { cleanDescription, DESCRIPTION_MAX_LENGTH } from "../picks/text.ts";
import { handlePickCard, handlePickSpecies, handlePicksMap, PHOTO_REPORT_REASONS } from "./picks-map.ts";
import { listSharedWithMe, revokeShare, sharePick } from "./pick-shares.ts";

export { type PickPresentation, pickPresentation };

// ─── Константи ─────────────────────────────────────────────────────────────

/** Тека з перевіреними фото точок. Клієнтські політики Storage її не покривають. */
export const FINAL_PHOTO_PREFIX = "picks";
/** Storage видає посилання для завантаження на 2 години. */
export const UPLOAD_URL_TTL_MS = 2 * 60 * 60 * 1000;
/** Допуск на неточний годинник телефона для `captured_at`. */
export const CAPTURED_AT_MAX_FUTURE_MS = 24 * 60 * 60 * 1000;

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const UPLOAD_PATH_RE = /^([0-9a-f-]{36})\/([0-9a-f-]{36})\.(jpg|png|webp)$/i;
const AI_LEVELS = ["high", "medium", "low"] as const;
const AI_TOP_MAX = 5;

export type Visibility = "private" | "public";

interface PickRow {
  id: string;
  pick_type: string;
  verification_status: string;
  captured_at?: string | null;
  reply_to?: string | null;
  ai_check?: Record<string, unknown> | null;
}

function pickResponse(row: PickRow): Record<string, unknown> {
  return {
    id: row.id,
    visibility: row.pick_type,
    ...pickPresentation(row.pick_type, row.verification_status),
  };
}

// ─── Залежності ────────────────────────────────────────────────────────────

export interface PicksDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

/** Операції з bucket `mushroom-photos` (сумісно з `supabase.storage.from(bucket)`). */
export interface PicksStorage {
  createSignedUploadUrl(
    path: string,
    options: { upsert: boolean },
  ): PromiseLike<{ data: { signedUrl: string; token: string; path: string } | null; error: unknown }>;
  download(path: string): PromiseLike<{ data: Blob | null; error: unknown }>;
  upload(
    path: string,
    body: Uint8Array,
    options: { contentType: string; upsert: boolean },
  ): PromiseLike<{ data: unknown; error: unknown }>;
  remove(paths: string[]): PromiseLike<{ data: unknown; error: unknown }>;
  /** Тимчасове посилання на перегляд фото (картка точки). */
  createSignedUrl(
    path: string,
    expiresIn: number,
  ): PromiseLike<{ data: { signedUrl: string } | null; error: unknown }>;
}

export interface PicksDeps {
  db: PicksDb;
  storage: PicksStorage;
  verify: TokenVerifier;
  /** Серверний секрет для зсуву публічної точки (див. `_shared/picks/fuzz.ts`). */
  fuzzSecret: string;
  now?: () => Date;
  newId?: () => string;
  parseExif?: ExifParser;
  /** Tests may inject a codec; deployed requests always use the actual encoder. */
  makePrivateThumbnail?: typeof privateThumbnail;
}

function validationError(message: string): HttpError {
  return new HttpError(422, "validation_error", message);
}

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-picks] ${what} failed:`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

function storageFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-picks] storage ${what} failed:`, error);
  throw new HttpError(500, "storage_error", "Не вдалося обробити фото. Спробуйте ще раз.");
}

function asObject(body: unknown): Record<string, unknown> {
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw validationError("Тіло запиту має бути JSON-об'єктом");
  }
  return body as Record<string, unknown>;
}

function parseClientId(value: unknown): string {
  if (typeof value !== "string" || !UUID_RE.test(value)) {
    throw validationError("client_id має бути UUID");
  }
  return value.toLowerCase();
}

// ─── B3.0: POST v1-picks/upload-url ────────────────────────────────────────

export interface UploadUrlInput {
  clientId: string;
  format: "jpeg" | "png" | "webp";
  sizeBytes: number;
}

export function validateUploadUrlBody(body: unknown): UploadUrlInput {
  const obj = asObject(body);
  const clientId = parseClientId(obj.client_id);

  const format = formatFromContentType(obj.content_type);
  if (!format) {
    throw new HttpError(400, "invalid_photo_format", "Фото має бути у форматі JPEG, PNG або WebP");
  }
  if (typeof obj.size_bytes !== "number" || !Number.isInteger(obj.size_bytes) || obj.size_bytes <= 0) {
    throw validationError("size_bytes має бути цілим числом байтів");
  }
  if (obj.size_bytes > MAX_PHOTO_BYTES) {
    throw new HttpError(400, "photo_too_large", "Фото завелике — максимум 5 МБ");
  }
  return { clientId, format, sizeBytes: obj.size_bytes };
}

/** Шлях «чернетки» фото: власна тека користувача + client_id. */
export function uploadPath(userId: string, clientId: string, format: "jpeg" | "png" | "webp"): string {
  return `${userId}/${clientId}.${IMAGE_EXT[format]}`;
}

/** Час дії посилання: `exp` із токена Storage, інакше — 2 години від зараз. */
export function uploadUrlExpiresAt(token: string, now: Date): string {
  try {
    const payload = token.split(".")[1];
    const json = atob(payload.replace(/-/g, "+").replace(/_/g, "/"));
    const exp = (JSON.parse(json) as { exp?: unknown }).exp;
    if (typeof exp === "number" && Number.isFinite(exp)) return new Date(exp * 1000).toISOString();
  } catch {
    // токен не у форматі JWT — беремо типовий термін дії
  }
  return new Date(now.getTime() + UPLOAD_URL_TTL_MS).toISOString();
}

async function createUploadUrl(
  req: Request,
  user: AuthUser,
  deps: PicksDeps,
  now: Date,
): Promise<Response> {
  requireHomeRegion(await loadHomeRegionId(deps.db, user.id));
  const input = validateUploadUrlBody(await readJson(req));

  const path = uploadPath(user.id, input.clientId, input.format);
  // Різних файлів за добу — не більше ліміту; повтор того самого файлу не рахується.
  const grant = await deps.db.rpc("take_pick_upload", { p_user_id: user.id, p_path: path });
  if (grant.error) dbFail("take_pick_upload", grant.error);
  if (grant.data !== true) {
    throw new HttpError(429, "upload_limit_reached", "Сьогодні вже забагато фото. Спробуйте завтра.", { "Retry-After": "3600" });
  }
  // upsert: повторний запит із тим самим client_id дає нове посилання на той самий шлях.
  const { data, error } = await deps.storage.createSignedUploadUrl(path, { upsert: true });
  if (error || !data) storageFail("createSignedUploadUrl", error);

  return ok({
    upload_url: data.signedUrl,
    path,
    token: data.token,
    expires_at: uploadUrlExpiresAt(data.token, now),
  }, req, 200, { "Cache-Control": "private, no-store" });
}

// ─── B3.1: POST v1-picks ───────────────────────────────────────────────────

/** Що ШІ на телефоні побачив на фото (ADR-018 §18.4): гриб, не впевнений, не гриб. */
const PHOTO_SUBJECTS = ["mushroom", "unclear", "not_mushroom"] as const;

export interface AiCheck {
  model_version: string;
  /** null — старий застосунок прислав порожній список: фото вважаємо неперевіреним. */
  subject: (typeof PHOTO_SUBJECTS)[number] | null;
  top: Array<{ species_id: string; level: (typeof AI_LEVELS)[number] }>;
  match: boolean;
  twin_alert: boolean;
}

export interface CreatePickInput {
  clientId: string;
  path: string;
  pathUserId: string;
  lat: number;
  lng: number;
  capturedAt: Date;
  visibility: Visibility;
  speciesId: string | null;
  description: string | null;
  aiCheck: AiCheck | null;
  /** Відповідь знахідкою на чужу публічну точку (B3.8, ADR-019 §19.5) — id цієї точки. */
  replyTo?: string | null;
  /** Телефон повідомив, що місце підмінене програмою (Android: mock location) — B3.8b. */
  locationMocked?: boolean | null;
  /** Additive capability during the old-APK compatibility window. */
  retainLocalPhoto: boolean;
  /** Відбиток знімка, який надсилає саме цей запит; старий застосунок не каже. */
  photoSha256: string | null;
  /** Контур лісу навколо публічної точки (ADR-019 §19.1); перевіряє `parseForestContour`. */
  forestContour: unknown;
}

/** Підказка ШІ з телефону: лише відомі поля, рівні — словами (жодних відсотків). */
export function validateAiCheck(value: unknown): AiCheck | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== "object" || Array.isArray(value)) {
    throw validationError("ai_check має бути об'єктом");
  }
  const obj = value as Record<string, unknown>;
  if (typeof obj.model_version !== "string" || obj.model_version.length < 1 || obj.model_version.length > 64) {
    throw validationError("ai_check.model_version — рядок до 64 символів");
  }
  if (!Array.isArray(obj.top) || obj.top.length > AI_TOP_MAX) {
    throw validationError(`ai_check.top — список до ${AI_TOP_MAX} видів`);
  }
  const top = obj.top.map((item) => {
    const t = (item ?? {}) as Record<string, unknown>;
    if (typeof t.species_id !== "string" || t.species_id.length < 1 || t.species_id.length > 64) {
      throw validationError("ai_check.top[].species_id — id виду з довідника");
    }
    if (typeof t.level !== "string" || !(AI_LEVELS as readonly string[]).includes(t.level)) {
      throw validationError("ai_check.top[].level — high, medium або low (без відсотків)");
    }
    return { species_id: t.species_id, level: t.level as (typeof AI_LEVELS)[number] };
  });
  if (typeof obj.match !== "boolean" || typeof obj.twin_alert !== "boolean") {
    throw validationError("ai_check.match і ai_check.twin_alert — true або false");
  }
  // Старі застосунки поля не мають: список видів є — отже, на фото був гриб.
  let subject: AiCheck["subject"] = top.length > 0 ? "mushroom" : null;
  if (obj.subject !== undefined && obj.subject !== null) {
    if (!(PHOTO_SUBJECTS as readonly unknown[]).includes(obj.subject)) {
      throw validationError("ai_check.subject — mushroom, unclear або not_mushroom");
    }
    if ((obj.subject === "mushroom") !== (top.length > 0)) {
      throw validationError("ai_check.top — види лише для subject = mushroom");
    }
    subject = obj.subject as AiCheck["subject"];
  }
  return { model_version: obj.model_version, subject, top, match: obj.match, twin_alert: obj.twin_alert };
}

export function validateCreateBody(body: unknown, now: Date): CreatePickInput {
  const obj = asObject(body);
  const clientId = parseClientId(obj.client_id);

  const pathMatch = typeof obj.path === "string" ? obj.path.match(UPLOAD_PATH_RE) : null;
  if (!pathMatch) {
    throw validationError("path — шлях до фото з відповіді upload-url");
  }
  if (pathMatch[2].toLowerCase() !== clientId) {
    throw validationError("path не відповідає client_id — візьміть path із відповіді upload-url");
  }

  if (typeof obj.lat !== "number" || !Number.isFinite(obj.lat) || obj.lat < -90 || obj.lat > 90) {
    throw validationError("lat — широта від -90 до 90");
  }
  if (typeof obj.lng !== "number" || !Number.isFinite(obj.lng) || obj.lng < -180 || obj.lng > 180) {
    throw validationError("lng — довгота від -180 до 180");
  }

  const capturedAt = typeof obj.captured_at === "string" ? new Date(obj.captured_at) : null;
  if (!capturedAt || Number.isNaN(capturedAt.getTime()) || !/^\d{4}-\d{2}-\d{2}T/.test(obj.captured_at as string)) {
    throw validationError("captured_at — час зйомки у форматі ISO 8601");
  }
  if (capturedAt.getTime() > now.getTime() + CAPTURED_AT_MAX_FUTURE_MS) {
    throw validationError("captured_at не може бути в майбутньому — перевірте час на телефоні");
  }

  if (obj.visibility !== "private" && obj.visibility !== "public") {
    throw validationError("visibility — private або public");
  }

  let speciesId: string | null = null;
  if (obj.species_id !== undefined && obj.species_id !== null) {
    if (typeof obj.species_id !== "string" || obj.species_id.length < 1 || obj.species_id.length > 64) {
      throw validationError("species_id — id виду з довідника або null («Не знаю»)");
    }
    speciesId = obj.species_id;
  }

  const description = cleanDescription(obj.description);
  if (!description.ok) {
    throw validationError(
      description.reason === "too_long"
        ? `Опис — до ${DESCRIPTION_MAX_LENGTH} символів`
        : "description — текст або null",
    );
  }

  let replyTo: string | null = null;
  if (obj.reply_to !== undefined && obj.reply_to !== null) {
    if (typeof obj.reply_to !== "string" || !UUID_RE.test(obj.reply_to)) {
      throw validationError("reply_to — id точки, яку підтверджуєте своєю знахідкою");
    }
    if (obj.visibility !== "public") {
      throw validationError("Відповідь знахідкою — лише публічна точка");
    }
    replyTo = obj.reply_to.toLowerCase();
  }

  if (obj.location_mocked !== undefined && obj.location_mocked !== null && typeof obj.location_mocked !== "boolean") {
    throw validationError("location_mocked — true або false");
  }

  if (obj.retain_local_photo !== undefined && typeof obj.retain_local_photo !== "boolean") {
    throw validationError("retain_local_photo — true або false");
  }
  const sha = obj.photo_sha256 ?? null;
  if (sha !== null && (typeof sha !== "string" || !/^[0-9a-f]{64}$/.test(sha))) {
    throw validationError("photo_sha256 — SHA-256 файлу, 64 шістнадцяткові цифри");
  }

  return {
    retainLocalPhoto: obj.retain_local_photo === true,
    photoSha256: sha as string | null,
    forestContour: obj.forest_contour,
    replyTo,
    locationMocked: typeof obj.location_mocked === "boolean" ? obj.location_mocked : null,
    clientId,
    path: (obj.path as string).toLowerCase(),
    pathUserId: pathMatch[1].toLowerCase(),
    lat: obj.lat,
    lng: obj.lng,
    capturedAt,
    visibility: obj.visibility,
    speciesId,
    description: description.text,
    aiCheck: validateAiCheck(obj.ai_check),
  };
}

async function findExistingPick(db: PicksDb, userId: string, clientId: string): Promise<PickRow | null> {
  const { data, error } = await db
    .from("mushroom_picks")
    .select("id, pick_type, verification_status, captured_at, reply_to, ai_check")
    .eq("user_id", userId)
    .eq("client_id", clientId)
    .maybeSingle();
  if (error) dbFail("mushroom_picks select", error);
  return (data as PickRow | null) ?? null;
}

/** Точка з цим id уже в базі, хоч відповідь на запис не дійшла; невідомо — `null`. */
async function createdDespiteError(db: PicksDb, userId: string, id: string): Promise<PickRow | null> {
  try {
    const { data, error } = await db
      .from("mushroom_picks")
      .select("id, pick_type, verification_status")
      .eq("user_id", userId)
      .eq("id", id)
      .maybeSingle();
    return error ? null : (data as PickRow | null) ?? null;
  } catch {
    return null;
  }
}

/** БД відповіла, що запису немає. Обрив зв'язку з нею (клас 08, PGRST0xx, без коду) цього не доводить. */
function rejectedByDatabase(error: unknown): boolean {
  const code = (error as { code?: unknown } | null)?.code;
  return typeof code === "string" && code !== "" && !code.startsWith("08") && !code.startsWith("PGRST0");
}

/** Відбиток надісланого файлу — до вирізання метаданих: чи той самий знімок прийшов удруге. */
async function photoSha256(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes as BufferSource);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * Чи знімок цього запиту — той самий, з якого створено точку. [sha256] — його відбиток, якщо вже відомий: файл за
 * посиланням спільний для всіх спроб, тож паралельна спроба могла його замінити або прибрати. Невідомо — `null`.
 */
async function samePhoto(deps: PicksDeps, path: string, row: PickRow, sha256: string | null): Promise<boolean | null> {
  const saved = row.ai_check?.photo_sha256;
  if (typeof saved !== "string") return null;
  if (sha256 !== null) return sha256 === saved;
  try {
    const { data, error } = await deps.storage.download(path);
    if (error || !data || data.size > MAX_PHOTO_BYTES) return null;
    return await photoSha256(new Uint8Array(await data.arrayBuffer())) === saved;
  } catch {
    return null;
  }
}

/**
 * Повтор запиту, на який точку вже створено. `photo_matches` і `captured_at` кажуть, який знімок збережено:
 * якщо людина встигла перезняти, на сервері попередній. Підтвердження, яке не встигло записатись, зараховуємо
 * зараз — але лише тієї точки, на яку відповідали під час створення.
 */
async function existingPick(
  req: Request,
  user: AuthUser,
  deps: PicksDeps,
  input: CreatePickInput,
  row: PickRow,
  sha256: string | null = input.photoSha256,
): Promise<Response> {
  const sameReply = input.replyTo && row.pick_type === "public" && row.ai_check?.reply_target === input.replyTo;
  const confirmation = !sameReply
    ? undefined
    : row.reply_to
    ? await savedConfirmation(deps.db, row.id)
    : await confirmByReply(deps.db, user.id, input.replyTo!, row.id);
  const photoMatches = await samePhoto(deps, input.path, row, sha256);
  return ok(
    {
      ...pickResponse(row),
      ...(row.captured_at ? { captured_at: row.captured_at } : {}),
      // null — порівняти не вдалося: застосунок не повинен вважати це «те саме фото».
      photo_matches: photoMatches,
      ...(confirmation ? { confirmation } : {}),
    },
    req,
    200,
  );
}

async function assertSpecies(db: PicksDb, input: CreatePickInput): Promise<void> {
  if (input.speciesId === null) {
    if (input.visibility === "public") {
      throw new HttpError(
        422,
        "species_required",
        "Щоб зробити точку публічною, оберіть вид зі списку. «Не знаю» — лише для приватних точок.",
      );
    }
    return;
  }
  const { data, error } = await db
    .from("mushroom_catalog")
    .select("id")
    .eq("id", input.speciesId)
    .maybeSingle();
  if (error) dbFail("mushroom_catalog select", error);
  if (!data) {
    throw new HttpError(422, "unknown_species", "Такого виду немає в довіднику. Оберіть вид зі списку.");
  }
}

const LIMIT_STATUS: Record<string, number> = {
  level_required: 403,
  // ADR-019 §19.10: до 5 приватних одночасно; тижневі ліміти нових приватних і публічних
  private_limit_reached: 429,
  weekly_limit_reached: 429,
  daily_limit_reached: 429, // старі БД до міграції 20261125100000
  validation_error: 422,
  species_required: 422,
  photo_check_required: 422,
  photo_not_mushroom: 422,
  own_pick: 422,
  registration_required: 403,
  report_limit_reached: 429,
  pick_not_found: 404,
  try_again: 503,
};

/** Відмова БД-функції лімітів → помилка API з її кодом і текстом. */
function limitError(code: unknown, message: unknown): HttpError {
  const c = typeof code === "string" && code ? code : "forbidden";
  return new HttpError(LIMIT_STATUS[c] ?? 403, c, typeof message === "string" ? message : undefined);
}

async function assertCanCreate(db: PicksDb, userId: string, visibility: Visibility): Promise<void> {
  const { data, error } = await db.rpc("can_create_pick", { p_user_id: userId, p_visibility: visibility });
  if (error) dbFail("can_create_pick", error);
  const row = (Array.isArray(data) ? data[0] : data) as
    | { allowed?: boolean; code?: string; message?: string }
    | null
    | undefined;
  if (!row) dbFail("can_create_pick", "empty result");
  if (row.allowed !== true) throw limitError(row.code, row.message);
}

/** HTTP-статус помилки Storage (у різних версіях SDK він лежить у різних полях). */
function storageStatus(error: unknown): number | null {
  if (!error || typeof error !== "object") return null;
  const e = error as { status?: unknown; statusCode?: unknown; originalError?: { status?: unknown } };
  for (const value of [e.status, e.statusCode, e.originalError?.status]) {
    const n = Number(value);
    if (value !== undefined && value !== null && Number.isFinite(n)) return n;
  }
  return null;
}

interface CheckedPhoto {
  bytes: Uint8Array;
  format: "jpeg" | "png" | "webp";
  exif: ExifCheck;
  /** Відбиток файлу, як його надіслав телефон. */
  sha256: string;
}

/** Читає «чернетку» зі Storage, перевіряє розмір, формат і EXIF, вирізає метадані. */
async function loadAndCheckPhoto(deps: PicksDeps, input: CreatePickInput): Promise<CheckedPhoto | null> {
  const { data, error } = await deps.storage.download(input.path);
  if (error || !data) {
    const status = storageStatus(error);
    if (status !== null && status >= 500) storageFail("download", error);
    return null; // файлу немає
  }
  if (data.size > MAX_PHOTO_BYTES) {
    await removeQuietly(deps.storage, input.path);
    throw new HttpError(400, "photo_too_large", "Фото завелике — максимум 5 МБ");
  }
  const original = new Uint8Array(await data.arrayBuffer());
  const format = detectImageFormatFromBytes(original);
  if (!format) {
    await removeQuietly(deps.storage, input.path);
    throw new HttpError(400, "invalid_photo_format", "Фото має бути у форматі JPEG, PNG або WebP");
  }
  // EXIF — лише підказка (ADR-018): перевіряємо до вирізання, результат зберігаємо в ai_check.
  const exif = await verifyExif(original, input.lat, input.lng, {
    referenceTime: input.capturedAt,
    parse: deps.parseExif,
  });
  return { bytes: stripImageMetadata(original, format), format, exif, sha256: await photoSha256(original) };
}

async function removeQuietly(storage: PicksStorage, path: string): Promise<void> {
  try {
    const { error } = await storage.remove([path]);
    if (error) console.warn("[v1-picks] storage cleanup failed");
  } catch {
    console.warn("[v1-picks] storage cleanup failed");
  }
}

async function createPick(
  req: Request,
  user: AuthUser,
  deps: PicksDeps,
  now: Date,
): Promise<Response> {
  const body = await readJson(req);

  // 1. Гість (ADR-001) не створює публічних точок — ще до решти перевірок.
  if (body !== null && typeof body === "object" && (body as Record<string, unknown>).visibility === "public") {
    assertRegistered(user);
  }

  // 2. Валідація тіла (разом з очищенням опису від контактів).
  const input = validateCreateBody(body, now);

  // 3. Фото — тільки зі своєї теки.
  if (input.pathUserId !== user.id.toLowerCase()) {
    throw new HttpError(403, "forbidden", "Це фото належить іншому користувачу");
  }

  // 4. Ідемпотентність: повтор з офлайн-черги повертає ту саму точку.
  const existing = await findExistingPick(deps.db, user.id, input.clientId);
  if (existing) return await existingPick(req, user, deps, input, existing);

  // 5. Тільки у своїй області (ADR-015 §15.2).
  await pointRegion(deps.db, user.id, input.lat, input.lng);

  // 6. Вид: «Не знаю» — лише приватна точка; id має бути в довіднику.
  await assertSpecies(deps.db, input);

  // 6б. Відповідь знахідкою (B3.8): чи можна підтверджувати цю точку — до створення (без відстані:
  //     її сервер перевіряє вже після, щоб не підказувати справжнє місце).
  if (input.replyTo) await assertCanConfirm(deps.db, user.id, input.replyTo, input.speciesId);

  // 6в. Публічна точка — лише з фото, яке перевірив ШІ на телефоні (ADR-018 §18.4).
  const noticeLabel = applyPhotoCheck(input);

  // 7. Опис уже очищено від контактів під час валідації (`_shared/picks/text.ts`).

  // 8. Ліміти (ADR-010/011/013) — рання відмова, до роботи з файлом.
  await assertCanCreate(deps.db, user.id, input.visibility);

  // 9. Фото: є у Storage, не завелике, справжнє зображення; метадані вирізаються.
  const photo = await loadAndCheckPhoto(deps, input);
  if (!photo) {
    // Чернетку міг уже прибрати паралельний запит, який створив цю саму точку.
    const created = await findExistingPick(deps.db, user.id, input.clientId);
    if (created) return await existingPick(req, user, deps, input, created);
    throw new HttpError(
      422,
      "photo_not_uploaded",
      "Фото ще не завантажено. Спершу завантажте його за посиланням з upload-url.",
    );
  }
  // За цим посиланням уже лежить інший знімок (паралельна спроба): точку з чужим фото не створюємо.
  if (input.photoSha256 !== null && input.photoSha256 !== photo.sha256) {
    throw new HttpError(422, "photo_not_uploaded", "Фото змінилося під час надсилання. Надішліть його ще раз.");
  }

  const id = (deps.newId ?? (() => crypto.randomUUID()))();

  // 10. Публічна точка: чужі бачать лише стабільно зсунуте місце (ADR-018 §18.5).
  const place = () => input.visibility === "public" ? displayPoint(deps, user.id, input, input.forestContour) : Promise.resolve(null);
  const first = await place();

  let stored = photo;
  // Old APKs delete their local photo after upload. Do not silently destroy
  // their only full-resolution copy. The upgraded client has a durable local copy.
  // This capability does not relax permission, quota, EXIF or upload checks.
  const thumbnail = input.visibility === "private" && input.retainLocalPhoto;
  if (thumbnail) {
    try {
      const bytes = await (deps.makePrivateThumbnail ?? privateThumbnail)(photo.bytes, photo.format);
      if (bytes.length > PRIVATE_THUMB_BYTES || detectImageFormatFromBytes(bytes) !== "jpeg") {
        throw new Error("Photo preview budget");
      }
      stored = { ...photo, bytes, format: "jpeg" };
    } catch (error) {
      // A missing codec is a retryable server failure. An invalid or oversized
      // decoded image is not accepted and never falls back to the original.
      if (error instanceof ThumbnailUnavailable) {
        throw new HttpError(503, "storage_error", "Не вдалося підготувати фото. Спробуйте ще раз.");
      }
      throw new HttpError(422, "invalid_photo_format", "Не вдалося підготувати мініатюру. Спробуйте перезняти фото.");
    }
  }
  const finalPath = `${FINAL_PHOTO_PREFIX}/${id}${thumbnail ? "-thumb" : ""}.${IMAGE_EXT[stored.format]}`;
  const uploaded = await deps.storage.upload(finalPath, stored.bytes, {
    contentType: IMAGE_MIME[stored.format],
    upsert: true,
  });
  if (uploaded.error) storageFail("upload", uploaded.error);

  // 11. Атомарна вставка: БД ще раз перевіряє client_id і ліміт під блокуванням
  //     користувача. Статус завжди 'pending' — його виставляє сама функція.
  const aiCheck = {
    ...(input.aiCheck ?? {}),
    exif: { has_exif: photo.exif.hasExif, verified: photo.exif.verified, reason: photo.exif.reason ?? null },
    // Що телефон сказав про джерело місця (null — старий застосунок, не повідомив).
    location: { mocked: input.locationMocked ?? null },
    // Для повтору, коли відповідь загубилась: той самий знімок і та сама відповідь знахідкою чи вже інші.
    photo_sha256: photo.sha256,
    ...(input.replyTo ? { reply_target: input.replyTo } : {}),
  };
  let inserted: { data: unknown; error: unknown };
  try {
    inserted = await writePlaced(first, place, (at) => deps.db.rpc("create_pick_guarded", {
      p_id: id,
      p_user_id: user.id,
      p_client_id: input.clientId,
      p_lat: input.lat,
      p_lng: input.lng,
      p_photo_path: finalPath,
      p_visibility: input.visibility,
      p_species_id: input.speciesId,
      p_description: input.description,
      p_ai_check: aiCheck,
      p_twin_alert: input.aiCheck?.twin_alert === true,
      p_captured_at: input.capturedAt.toISOString(),
      ...at,
    }));
  } catch (err) {
    inserted = { data: null, error: err };
  }
  const { data, error } = inserted;
  let result = data as
    | { allowed?: boolean; created?: boolean; code?: string; message?: string; pick?: PickRow }
    | null;
  if (error || !result) {
    // Збій відповіді — не доказ, що точки немає: запис міг завершитись. Фото прибираємо, лише коли БД прямо
    // відмовила; інакше або знаходимо створену точку, або лишаємо файл плановому очищенню.
    const row = await createdDespiteError(deps.db, user.id, id);
    if (row) result = { allowed: true, created: true, pick: row };
    else if (rejectedByDatabase(error)) await removeQuietly(deps.storage, finalPath);
  }
  if (!result) {
    dbFail("create_pick_guarded", error ?? "empty result");
  }
  if (result.allowed !== true) { // ліміт вичерпав паралельний запит
    await removeQuietly(deps.storage, finalPath);
    throw limitError(result.code, result.message);
  }
  if (!result.pick) {
    await removeQuietly(deps.storage, finalPath);
    dbFail("create_pick_guarded", "no pick in result");
  }
  if (result.created !== true) { // цю точку щойно створив паралельний повтор запиту
    await removeQuietly(deps.storage, finalPath);
    const row = await findExistingPick(deps.db, user.id, input.clientId);
    return row
      ? await existingPick(req, user, deps, input, row, input.photoSha256 ?? photo.sha256)
      : ok({ ...pickResponse(result.pick), photo_matches: null }, req, 200);
  }

  await removeQuietly(deps.storage, input.path); // чернетка більше не потрібна
  console.log(
    `[v1-picks] created visibility=${input.visibility} exif=${
      photo.exif.verified ? "ok" : photo.exif.reason ?? "none"
    }`,
  );

  // 12. Відповідь знахідкою: зарахувати підтвердження (відстань, EXIF, взаємний ліміт) і бали.
  const confirmation = input.replyTo ? await confirmByReply(deps.db, user.id, input.replyTo, id) : undefined;

  // 13. Підписи й кольори — із сервера.
  return ok(
    {
      ...pickResponse(result.pick),
      ...(confirmation ? { confirmation } : {}),
      ...(noticeLabel ? { notice_label: noticeLabel } : {}),
    },
    req,
    201,
  );
}

/**
 * «Не гриб» не публікуємо. Фото не перевірено (немає ШІ на телефоні або старий застосунок) — точка стає
 * приватною, повертаємо пояснення для людини; відповідь знахідкою буває лише публічною, тож це відмова.
 */
function applyPhotoCheck(input: CreatePickInput): string | null {
  if (input.visibility !== "public") return null;
  const subject = input.aiCheck?.subject ?? null;
  if (subject === "not_mushroom") {
    throw new HttpError(422, "photo_not_mushroom", "На фото не видно гриба. Перезніміть або збережіть точку приватною.");
  }
  if (subject !== null) return null;
  if (input.replyTo) {
    throw new HttpError(
      422,
      "photo_check_required",
      "Щоб підтвердити точку, ШІ на телефоні має перевірити фото. Завантажте ШІ у «Розпізнати» в останній версії застосунку.",
    );
  }
  input.visibility = "private";
  return "Фото не перевірено ШІ, тому точку збережено приватною. Завантажте ШІ у «Розпізнати» й опублікуйте її з картки точки.";
}

/**
 * Зсунуте місце публічної точки (ADR-018 §18.5, ADR-019 §19.6): у тому самому лісі, якщо телефон надіслав його
 * контур, і зі зсувом сусідніх точок автора. `pickId` — точку публікують знову: показане місце не змінюється.
 */
async function displayPoint(
  deps: PicksDeps,
  userId: string,
  at: { lat: number; lng: number },
  forestContour: unknown,
  pickId: string | null = null,
): Promise<Placement> {
  const { data, error } = await deps.db.rpc("pick_neighbour_displays", {
    p_user_id: userId,
    p_lat: at.lat,
    p_lng: at.lng,
    p_pick_id: pickId,
  });
  if (error || !Array.isArray(data)) dbFail("pick_neighbour_displays", error ?? "not a list");
  const display = chooseDisplay(
    at,
    parseForestContour(forestContour, at),
    data as KnownDisplay[],
    await fuzzOffset(fuzzSeed(userId, at.lat, at.lng), deps.fuzzSecret),
  );
  return {
    p_display_lat: display.lat,
    p_display_lng: display.lng,
    p_shift_seen: { lat: at.lat, lng: at.lng, pick_id: pickId, known: data },
  };
}

/** Показане місце й те, на що спирався розрахунок: базі для звірки перед записом. */
interface Placement {
  p_display_lat: number | null;
  p_display_lng: number | null;
  p_shift_seen: unknown;
}
const NOT_PLACED: Placement = { p_display_lat: null, p_display_lng: null, p_shift_seen: null };
const PLACE_ATTEMPTS = 5;

/**
 * Записати точку з показаним місцем. Поки рахували, автор міг опублікувати іншу точку поруч: тоді база нічого не
 * записує (`shift_changed`), і місце рахуємо знову — з її зсувом. Інакше дві точки мали б різні зсуви, а це видає справжнє місце.
 */
async function writePlaced(
  first: Placement | null,
  place: () => Promise<Placement | null>,
  write: (at: Placement) => PromiseLike<{ data: unknown; error: unknown }>,
): Promise<{ data: unknown; error: unknown }> {
  let at = first;
  for (let attempt = 1;; attempt++) {
    const res = await write(at ?? NOT_PLACED);
    if (res.error || (res.data as { code?: unknown } | null)?.code !== "shift_changed") return res;
    if (attempt === PLACE_ATTEMPTS) return { data: { ...(res.data as object), code: "try_again", message: "Не вдалося опублікувати точку. Спробуйте ще раз." }, error: null };
    at = await place();
  }
}

// ─── Підтвердження відповіддю знахідкою (B3.8, ADR-019 §19.5) ──────────────

const CONFIRM_STATUS: Record<string, number> = {
  pick_not_found: 404,
  own_pick: 422,
  species_mismatch: 422,
  already_confirmed: 409,
  attempts_exhausted: 409,
};

/** Чому відповідь не зарахована — словами для людини (без відстаней і координат). */
export const CONFIRM_REASON_LABEL: Record<string, string> = {
  too_far: "Знахідка далі ніж 200 м від точки — збережено як вашу публічну точку, але точку не підтверджено",
  exif_unverified: "Не вдалося перевірити місце фото — точку збережено, але не підтверджено",
  pair_limit: "Ви вже кілька разів підтверджували точки цього грибника — цю знахідку збережено без підтвердження",
  mock_location: "Телефон повідомив, що місце підмінене програмою — знахідку збережено, але точку не підтверджено",
  location_unknown: "Оновіть застосунок, щоб підтверджувати точки — знахідку збережено без підтвердження",
};

async function assertCanConfirm(db: PicksDb, userId: string, targetId: string, speciesId: string | null): Promise<void> {
  const { data, error } = await db.rpc("can_confirm_pick", {
    p_user_id: userId,
    p_target_id: targetId,
    p_species_id: speciesId,
  });
  if (error) dbFail("can_confirm_pick", error);
  const r = (data ?? {}) as { allowed?: boolean; code?: string; message?: string };
  if (r.allowed === true) return;
  const code = r.code ?? "validation_error";
  throw new HttpError(CONFIRM_STATUS[code] ?? 422, code, r.message ?? "Цю точку зараз не можна підтвердити");
}

interface ConfirmResult {
  ok?: boolean;
  counted?: boolean;
  reason?: string | null;
  message?: string;
}

const confirmationView = (r: ConfirmResult) => ({
  counted: r.counted === true,
  label: r.counted === true
    ? "Дякуємо! Ви підтвердили точку своєю знахідкою"
    : CONFIRM_REASON_LABEL[r.reason ?? ""] ?? "Точку збережено, але не підтверджено",
});

/** Чим закінчилось підтвердження цією знахідкою, якщо воно вже записане; ні або невідомо — `undefined`. */
async function savedConfirmation(db: PicksDb, replyId: string): Promise<Record<string, unknown> | undefined> {
  const { data, error } = await db.from("pick_confirmations").select("counted, reason").eq("reply_pick_id", replyId).maybeSingle();
  if (error) logProviderFailure("warn", "[v1-picks] confirmation read failed:", error);
  return error || !data ? undefined : confirmationView(data as ConfirmResult);
}

async function confirmByReply(
  db: PicksDb,
  userId: string,
  targetId: string,
  replyId: string,
): Promise<Record<string, unknown>> {
  // Точку-відповідь уже створено — збій тут не скасовує її, лише лишає без підтвердження.
  const call = async () => {
    const { data, error } = await db.rpc("confirm_pick", {
      p_user_id: userId,
      p_target_id: targetId,
      p_reply_pick_id: replyId,
    });
    if (error) throw error;
    return data;
  };
  try {
    let data: unknown;
    try {
      data = await call();
    } catch {
      // Точку вже створено, вдруге людина не надішле — ще одна спроба.
      data = await call();
    }
    if ((data as { code?: string } | null)?.code === "already_confirmed") {
      // Можливо, це записала наша перша спроба — тоді результат у базі, і він не завжди «зараховано».
      const mine = await savedConfirmation(db, replyId);
      if (mine) return mine;
    }
    const r = (data ?? {}) as ConfirmResult;
    if (r.ok !== true) {
      return { counted: false, label: r.message ?? "Точку збережено, але не підтверджено" };
    }
    return confirmationView(r);
  } catch (err) {
    logProviderFailure("error", "[v1-picks] confirm_pick failed:", err);
    return { counted: false, label: "Точку збережено, але підтвердження не вдалося — спробуйте пізніше" };
  }
}

// ─── Маршрутизація ─────────────────────────────────────────────────────────

export type PicksRoute =
  | { kind: "create" }
  | { kind: "upload-url" }
  | { kind: "map" }
  | { kind: "species" }
  | { kind: "card"; id: string }
  | { kind: "shares"; id: string; friendId: string | null }
  | { kind: "photo-report"; id: string }
  | { kind: "shared" }
  | { kind: "deleted" };

// ─── Зміна й видалення своєї точки (B3.4) ──────────────────────────────────

interface UpdatePickInput {
  visibility: Visibility | null;
  /** undefined — опис не змінюється; null — прибрати. */
  description: string | null | undefined;
  /** Перевірка фото на телефоні — для публікації точки, фото якої ще не перевірено. */
  aiCheck: AiCheck | null;
  /** Контур лісу навколо точки — для публікації (ADR-019 §19.6). */
  forestContour: unknown;
}

export function validateUpdateBody(body: unknown): UpdatePickInput {
  if (body === null || typeof body !== "object" || Array.isArray(body)) throw validationError("Очікується JSON-об'єкт");
  const obj = body as Record<string, unknown>;
  const unknownKeys = Object.keys(obj).filter((k) => !["visibility", "description", "ai_check", "forest_contour"].includes(k));
  if (unknownKeys.length) {
    throw validationError(`Змінити можна лише видимість і опис (фото й вид не змінюються): ${unknownKeys.join(", ")}`);
  }
  let visibility: Visibility | null = null;
  if (obj.visibility !== undefined) {
    if (obj.visibility !== "private" && obj.visibility !== "public") throw validationError("visibility — private або public");
    visibility = obj.visibility;
  }
  let description: string | null | undefined;
  if ("description" in obj) {
    const d = cleanDescription(obj.description);
    if (!d.ok) {
      throw validationError(d.reason === "too_long" ? `Опис — до ${DESCRIPTION_MAX_LENGTH} символів` : "description — текст або null");
    }
    description = d.text;
  }
  if (visibility === null && description === undefined) throw validationError("Нічого змінювати: передайте visibility або description");
  const aiCheck = validateAiCheck(obj.ai_check);
  if (aiCheck && visibility !== "public") throw validationError("ai_check — лише разом із visibility = public");
  return { visibility, description, aiCheck, forestContour: obj.forest_contour };
}

async function updatePick(req: Request, pickId: string, user: AuthUser, deps: PicksDeps): Promise<Response> {
  const input = validateUpdateBody(await readJson(req));
  // Гість (ADR-001) не робить точку публічною.
  if (input.visibility === "public") assertRegistered(user);

  // Для публікації потрібне зсунуте місце: його рахує сервер із точних координат (ADR-018 §18.5).
  let place: () => Promise<Placement | null> = () => Promise.resolve(null);
  if (input.visibility === "public") {
    const regionId = requireHomeRegion(await loadHomeRegionId(deps.db, user.id));
    const { data, error } = await deps.db.rpc("get_pick_card_guarded", { p_user_id: user.id, p_region_id: regionId, p_pick_id: pickId });
    if (error) { if ((error as {message?:string}).message==="outside_home_region") throw new HttpError(403,"outside_home_region","Область більше не доступна"); dbFail("get_pick_card_guarded",error); }
    const card = data as { is_mine?: boolean; lat?: number; lng?: number } | null;
    if (!card || card.is_mine !== true || typeof card.lat !== "number" || typeof card.lng !== "number") {
      throw new HttpError(404, "pick_not_found", "Точку не знайдено");
    }
    const exact = { lat: card.lat, lng: card.lng };
    place = () => displayPoint(deps, user.id, exact, input.forestContour, pickId);
  }

  const { data, error } = await writePlaced(await place(), place, (at) => deps.db.rpc("update_pick_guarded", {
    p_user_id: user.id,
    p_pick_id: pickId,
    p_visibility: input.visibility,
    p_set_description: input.description !== undefined,
    p_description: input.description ?? null,
    ...at,
    p_ai_check: input.aiCheck,
  }));
  if (error) dbFail("update_pick_guarded", error);
  const res = data as { ok?: boolean; code?: string; message?: string; pick?: PickRow & { description?: string | null } } | null;
  if (!res) dbFail("update_pick_guarded", "empty result");
  if (res.ok !== true || !res.pick) throw limitError(res.code, res.message);
  return ok({ ...pickResponse(res.pick), description: res.pick.description ?? null }, req);
}

async function deletePick(req: Request, pickId: string, user: AuthUser, deps: PicksDeps): Promise<Response> {
  const { data, error } = await deps.db.rpc("delete_pick", { p_user_id: user.id, p_pick_id: pickId });
  if (error) dbFail("delete_pick", error);
  // Чужа, вже видалена чи неіснуюча точка — однаково 404 (не розкриваємо чужі точки).
  if (data !== true) throw new HttpError(404, "pick_not_found", "Точку не знайдено");
  return ok({ deleted: true }, req);
}

const DELETED_CHECK_MAX = 100;

/**
 * Які з названих власних точок уже видалено (з будь-якого телефона) — щоб прибрати їхні фото з цього.
 * Чужі й невідомі id просто не потрапляють у відповідь.
 */
async function listDeleted(req: Request, user: AuthUser, deps: PicksDeps): Promise<Response> {
  const { ids } = asObject(await readJson(req));
  if (!Array.isArray(ids) || ids.length < 1 || ids.length > DELETED_CHECK_MAX || !ids.every((id) => typeof id === "string" && UUID_RE.test(id))) {
    throw validationError(`ids — від 1 до ${DELETED_CHECK_MAX} id точок`);
  }
  const { data, error } = await deps.db
    .from("mushroom_picks")
    .select("id, deleted_at")
    .eq("user_id", user.id)
    .in("id", ids);
  if (error || !Array.isArray(data)) dbFail("mushroom_picks deleted", error ?? "not a list");
  const rows = data as Array<{ id: string; deleted_at: string | null }>;
  return ok({ deleted: rows.filter((r) => r.deleted_at !== null).map((r) => r.id) }, req, 200, { "Cache-Control": "private, no-store" });
}

/** Скарга на фото чужої публічної точки: лише причина зі списку, без тексту. Саму точку скарга не змінює. */
async function reportPhoto(req: Request, pickId: string, user: AuthUser, deps: PicksDeps): Promise<Response> {
  assertRegistered(user);
  const body = asObject(await readJson(req));
  const reason = PHOTO_REPORT_REASONS.find((r) => r.id === body.reason);
  if (!reason) throw validationError(`reason — ${PHOTO_REPORT_REASONS.map((r) => r.id).join(", ")}`);
  const regionId = await requestedRegion(deps.db, user.id, new URL(req.url));
  const { data, error } = await deps.db.rpc("report_pick_photo_guarded", {
    p_user_id: user.id,
    p_region_id: regionId,
    p_pick_id: pickId,
    p_reason: reason.id,
  });
  if (error) { if ((error as {message?:string}).message==="outside_home_region") throw new HttpError(403,"outside_home_region","Область більше не доступна"); dbFail("report_pick_photo_guarded",error); }
  const res = data as { ok?: boolean; hidden?: boolean; code?: string; message?: string } | null;
  if (!res) dbFail("report_pick_photo_guarded", "empty result");
  if (res.ok !== true) throw limitError(res.code, res.message);
  return ok({
    photo_hidden: res.hidden === true,
    label: res.hidden === true ? "Дякуємо! Фото приховано" : "Дякуємо! Скаргу на фото враховано",
  }, req);
}

export function parsePicksRoute(url: URL): PicksRoute {
  const m = url.pathname.match(/\/v1-picks((?:\/[^/]+){0,3})\/?$/);
  const parts = m ? m[1].split("/").filter(Boolean) : null;
  if (parts && parts.length >= 2 && UUID_RE.test(parts[0]) && parts[1] === "shares") {
    if (parts.length === 2) return { kind: "shares", id: parts[0].toLowerCase(), friendId: null };
    if (UUID_RE.test(parts[2])) return { kind: "shares", id: parts[0].toLowerCase(), friendId: parts[2].toLowerCase() };
  }
  if (parts?.length === 2 && UUID_RE.test(parts[0]) && parts[1] === "photo-report") {
    return { kind: "photo-report", id: parts[0].toLowerCase() };
  }
  const tail = parts && parts.length <= 1 ? (parts[0] ?? "") : null;
  if (tail === "") return { kind: "create" };
  if (tail === "shared") return { kind: "shared" };
  if (tail === "upload-url") return { kind: "upload-url" };
  if (tail === "deleted") return { kind: "deleted" };
  if (tail === "map") return { kind: "map" };
  if (tail === "species") return { kind: "species" };
  if (tail !== null && UUID_RE.test(tail)) return { kind: "card", id: tail.toLowerCase() };
  throw new HttpError(404, "not_found", "Невідомий шлях v1-picks");
}

export async function handlePicks(req: Request, deps: PicksDeps): Promise<Response> {
  const url = new URL(req.url);
  const route = parsePicksRoute(url);
  const reads = route.kind === "map" || route.kind === "species" || route.kind === "shared";
  assertMethod(
    req,
    route.kind === "card"
      ? ["GET", "PATCH", "DELETE"]
      : route.kind === "shares"
      ? (route.friendId ? ["DELETE"] : ["POST", "DELETE"])
      : reads
      ? ["GET"]
      : ["POST"],
  );
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-picks");
  const now = deps.now ? deps.now() : new Date();

  switch (route.kind) {
    case "upload-url":
      return await createUploadUrl(req, user, deps, now);
    case "create":
      return await createPick(req, user, deps, now);
    case "map":
      return await handlePicksMap(req, url, user, deps);
    case "species":
      return await handlePickSpecies(req, deps);
    case "card":
      if (req.method === "PATCH") return await updatePick(req, route.id, user, deps);
      if (req.method === "DELETE") return await deletePick(req, route.id, user, deps);
      return await handlePickCard(req, route.id, user, deps);
    case "shares":
      if (req.method === "POST") return await sharePick(req, route.id, user, deps);
      return await revokeShare(req, route.id, route.friendId, user, deps);
    case "photo-report":
      return await reportPhoto(req, route.id, user, deps);
    case "shared":
      return await listSharedWithMe(req, user, deps);
    case "deleted":
      return await listDeleted(req, user, deps);
  }
}
