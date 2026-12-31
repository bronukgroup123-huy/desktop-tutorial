// ============================================================================
// GET / PATCH v1-me — профіль, онбординг і Home Region
// (BACKEND_PLAN B1.3, B1.6, B1.9; ADR-001, ADR-016)
//
// GET    → { data: profile }   (ім'я, @нік, аватар, рівень, онбординг, область)
// GET    ?check_handle=<нік> → { data: { handle, available, reason } }
// GET    ?trophies=1 → { data: { trophies, earned_count, total, new_labels } } — трофеї-медальйони
// GET    ?avatars=1 → { data: { current, can_change, reason_label, groups } } — вибір готового аватара
// PATCH  { name?, handle?, avatar?, home_region_slug?, accept_terms_version?, referral_code? } → { data: profile }
//        referral_code — код запрошення з Play Install Referrer (B9.5, ADR-021 §21.4); можна й гостю.
//        Невдалий код не зриває онбординг: відповідь 200 з `referral: { applied: false, label }`.
// PATCH  { downloaded: "basemap" | "catalog_photos" | "ai_model" } → { data: profile + download_bonus }
//        Завантаження для офлайну завершено: +10 спор раз за кожне (PO 2026-12-06). Гостю — після входу.
// GET ?spores=1 → баланс «спор», історія, за що нараховуються (B9.6a)
// GET ?cat=1 → подарунок від кота на сьогодні; POST /v1-me/cat-gift → забрати (раз на добу, PO 2026-12-16)
// DELETE → { data: { deleted: true } } — видалити акаунт (вимога Google Play)
//
// Ім'я, нік і аватар — лише після входу через Google (ADR-021 §21.2.1): гостю 403.
//
// Клієнт не вирішує, який екран онбордингу показати і чи можна змінити область:
// сервер віддає onboarding.next_step і region_change.allowed (Thin Client).
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import {
  assertMethod,
  HttpError,
  ok,
  readJson,
  requireLimitedUser,
  type AuthUser,
  type TokenVerifier,
} from "../http.ts";
import {
  HANDLE_CHANGE_DAYS,
  handleKey,
  isValidName,
  levelOf,
  validateHandle,
  validateName,
} from "./profile-rules.ts";
import { type Avatar, avatarChoices, publicAvatar, validatePresetAvatar } from "./avatars.ts";
import { countFinds, refreshTrophies, TROPHIES } from "./trophy-catalog.ts";
import { catGiftState, claimCatGift, mySpores, recordMilestone, rewardFeed, rewardFeedSeen, sporesLabel } from "./spores.ts";
import { loadEquipped } from "./shop.ts";
import { getProFeatures } from "./pro.ts";

/** Поточна версія EULA / Privacy Policy. Зміна версії → користувач знову бачить крок згоди. */
export const CURRENT_TERMS_VERSION = "2026-11";
export const CONSENT_DOCS = ["eula", "privacy"] as const;

export const ME_SLUG_REGEX = /^[a-z0-9][a-z0-9_-]{1,31}$/;
export const ONBOARDING_FIX_WINDOW_MS = 24 * 60 * 60 * 1000;

// `select_region` більше не надсилається (PO 2026-12-06, ADR-016 §16.4): область вибирають на вкладці «Карта»
// перед завантаженням карти, а не в онбордингу. Значення лишається в типі для старих збірок застосунку.
export type NextStep = "select_region" | "accept_terms" | "profile" | "done";

export const NEXT_STEP_LABEL: Record<NextStep, string> = {
  select_region: "Оберіть свою область",
  accept_terms: "Прийміть умови користування та політику конфіденційності",
  profile: "Як вас звати? Придумайте нік",
  done: "Готово",
};

// ─── Зміна Home Region (ADR-016) ───────────────────────────────────────────

export type RegionChangeSource =
  | "onboarding"
  | "before_map"
  | "no_local_map"
  | "onboarding_fix"
  | "pro"
  | "support"
  | "legacy";

export interface RegionChangeLogRow {
  source: RegionChangeSource;
  changed_at: string;
}

export const REGION_BEFORE_MAP_LABEL = "Поки офлайн карту не завантажено, область можна змінити";
export const REGION_NO_LOCAL_MAP_LABEL = "Офлайн карти на цьому телефоні немає — область можна змінити раз на 30 днів";
/** Без карти на телефоні (перевстановлення, новий телефон) — одна зміна на 30 днів (PO 2026-12-10). */
export const NO_LOCAL_MAP_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;

/** Дата за Києвом «дд.мм.рррр». */
function kyivDate(ms: number): string {
  return new Intl.DateTimeFormat("uk-UA", {
    timeZone: "Europe/Kyiv",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
  }).format(new Date(ms));
}

export type RegionChangeDecision =
  | { allowed: true; source: RegionChangeSource; reason_label: string }
  | { allowed: false; reason_label: string };

/**
 * Чи може користувач змінити вже обрану область.
 *  0) поки офлайн карту жодного разу не завантажено — вільно (PO 2026-12-06, ADR-016 §16.4.5);
 *  0а) карту завантажували, але на ЦЬОМУ телефоні її немає (перевстановлення, новий телефон) —
 *      одна зміна на 30 днів (PO 2026-12-10, ADR-016 §16.4.6);
 *  1) протягом 24 год після останнього вибору до завантаження — одне безкоштовне виправлення;
 *  2) у Pro — рівно одна зміна за весь час;
 *  3) інакше — тільки через підтримку.
 * `hasProRegionChange` — feature з entitlements (B6.3); до запуску Pro завжди false.
 * `mapDownloaded` — чи є подія завантаження офлайн карти (`download_events`, item `basemap`).
 * `mapOnDevice` — чи є карта на телефоні, з якого запит (каже застосунок; старі збірки не кажуть → true).
 */
export function decideRegionChange(
  log: RegionChangeLogRow[],
  now: Date,
  hasProRegionChange: boolean,
  mapDownloaded = true,
  mapOnDevice = true,
): RegionChangeDecision {
  if (!mapDownloaded) {
    return { allowed: true, source: "before_map", reason_label: REGION_BEFORE_MAP_LABEL };
  }
  let noMapNext: number | undefined;
  if (!mapOnDevice) {
    const lastNoMap = log
      .filter((r) => r.source === "no_local_map")
      .map((r) => new Date(r.changed_at).getTime())
      .sort((a, b) => b - a)[0];
    if (lastNoMap === undefined || now.getTime() - lastNoMap >= NO_LOCAL_MAP_WINDOW_MS) {
      return { allowed: true, source: "no_local_map", reason_label: REGION_NO_LOCAL_MAP_LABEL };
    }
    noMapNext = lastNoMap + NO_LOCAL_MAP_WINDOW_MS;
  }
  const fixUsed = log.some((r) => r.source === "onboarding_fix");
  const proUsed = log.some((r) => r.source === "pro");
  // Вибір, з яким завантажили карту, — останній до завантаження (або без карти на телефоні).
  const firstChoice = log
    .filter((r) => r.source === "onboarding" || r.source === "before_map" || r.source === "no_local_map")
    .map((r) => new Date(r.changed_at).getTime())
    .sort((a, b) => b - a)[0];

  if (
    firstChoice !== undefined && !fixUsed &&
    now.getTime() - firstChoice <= ONBOARDING_FIX_WINDOW_MS
  ) {
    return {
      allowed: true,
      source: "onboarding_fix",
      reason_label: "Область можна безкоштовно змінити один раз протягом 24 годин після вибору",
    };
  }
  if (hasProRegionChange && !proUsed) {
    return {
      allowed: true,
      source: "pro",
      reason_label: "У Pro область можна змінити один раз",
    };
  }
  if (noMapNext !== undefined) {
    return {
      allowed: false,
      reason_label: `Без карти на телефоні область можна змінити раз на 30 днів — наступна зміна з ${
        kyivDate(noMapNext)
      }`,
    };
  }
  return {
    allowed: false,
    reason_label: proUsed
      ? "Область уже змінено. Повторна зміна — тільки через підтримку"
      : "Зміна області доступна один раз у Pro або через підтримку",
  };
}

// ─── Валідація PATCH ───────────────────────────────────────────────────────

export interface UpdateMeInput {
  name?: string;
  handle?: string;
  /** Готовий аватар `{ kind: "preset", id }` — перевіряється з рівнем під час збереження. */
  avatar?: Record<string, unknown>;
  home_region_slug?: string;
  extra_region_slug?: string;
  accept_terms_version?: string;
  /** Код запрошення (Install Referrer) — великими літерами. */
  referral_code?: string;
  /** Завершене завантаження для офлайну — бонус «спор» (record_download). */
  downloaded?: DownloadItem;
  /** Чи є офлайн карта на телефоні, з якого запит (ADR-016 §16.4.6). */
  map_on_device?: boolean;
}

export const DOWNLOAD_ITEMS = ["basemap", "catalog_photos", "ai_model"] as const;
export type DownloadItem = typeof DOWNLOAD_ITEMS[number];

const DOWNLOAD_LABEL: Record<DownloadItem, string> = {
  basemap: "офлайн карту",
  catalog_photos: "фото довідника",
  ai_model: "ШІ-розпізнавач",
};

export function validateUpdateMe(body: unknown): UpdateMeInput {
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw new HttpError(400, "invalid_body", "Очікується JSON-об'єкт");
  }
  const obj = body as Record<string, unknown>;
  const input: UpdateMeInput = {};

  if (obj.name !== undefined) input.name = validateName(obj.name);
  if (obj.handle !== undefined) input.handle = validateHandle(obj.handle);
  if (obj.avatar !== undefined) {
    if (obj.avatar === null || typeof obj.avatar !== "object" || Array.isArray(obj.avatar)) {
      throw new HttpError(400, "invalid_avatar", "Оберіть один із готових аватарів");
    }
    input.avatar = obj.avatar as Record<string, unknown>;
  }
  if (obj.home_region_slug !== undefined) {
    if (typeof obj.home_region_slug !== "string" || !ME_SLUG_REGEX.test(obj.home_region_slug)) {
      throw new HttpError(400, "invalid_region_slug", "Некоректний slug області");
    }
    input.home_region_slug = obj.home_region_slug;
  }
  if (obj.extra_region_slug !== undefined) {
    if (typeof obj.extra_region_slug !== "string" || !ME_SLUG_REGEX.test(obj.extra_region_slug)) {
      throw new HttpError(400, "invalid_region_slug", "Некоректний slug області");
    }
    if (Object.keys(obj).some((key) => key !== "extra_region_slug" && key !== "map_on_device")) {
      throw new HttpError(400, "invalid_region_change", "Обирайте додаткову область окремо від інших налаштувань.");
    }
    input.extra_region_slug = obj.extra_region_slug;
  }
  if (obj.accept_terms_version !== undefined) {
    if (typeof obj.accept_terms_version !== "string") {
      throw new HttpError(400, "invalid_terms_version", "Версія умов — рядок");
    }
    if (obj.accept_terms_version !== CURRENT_TERMS_VERSION) {
      throw new HttpError(
        409,
        "terms_version_outdated",
        "Умови оновились — перегляньте актуальну версію",
      );
    }
    input.accept_terms_version = obj.accept_terms_version;
  }

  if (obj.referral_code !== undefined) {
    if (typeof obj.referral_code !== "string" || !/^[A-Za-z0-9]{6,12}$/.test(obj.referral_code.trim())) {
      throw new HttpError(400, "invalid_referral_code", "Код запрошення — 6–12 латинських літер і цифр");
    }
    input.referral_code = obj.referral_code.trim().toUpperCase();
  }

  if (obj.map_on_device !== undefined) {
    if (typeof obj.map_on_device !== "boolean") {
      throw new HttpError(400, "invalid_map_on_device", "map_on_device — true або false");
    }
    input.map_on_device = obj.map_on_device;
  }

  if (obj.downloaded !== undefined) {
    if (typeof obj.downloaded !== "string" || !(DOWNLOAD_ITEMS as readonly string[]).includes(obj.downloaded)) {
      throw new HttpError(400, "invalid_download", "Невідоме завантаження");
    }
    input.downloaded = obj.downloaded as DownloadItem;
  }

  if (Object.keys(input).length === 0) {
    throw new HttpError(400, "invalid_body", "Потрібне хоча б одне поле");
  }
  return input;
}

// ─── Профіль ───────────────────────────────────────────────────────────────

export interface MeDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export interface MeStorageEntry {
  id?: string | null;
  name: string;
}

export interface MePhotoStorage {
  list(
    prefix: string,
    options: {
      limit: number;
      offset: number;
      sortBy: { column: "name"; order: "asc" };
    },
  ): PromiseLike<{ data: MeStorageEntry[] | null; error: unknown }>;
  remove(paths: string[]): PromiseLike<{ error: unknown }>;
}

export interface MeContext {
  db: MeDb;
  user: AuthUser;
  now: Date;
  /** Server-authoritative features (loaded only for the relevant profile operations). */
  proFeatures: string[];
  /** Чи є офлайн карта на телефоні, з якого запит; `undefined` (старі збірки) — вважаємо, що є. */
  mapOnDevice?: boolean;
}

const ACCOUNT_PHOTO_PAGE_SIZE = 100;
const ACCOUNT_PHOTO_REMOVE_BATCH = 100;
const MAX_ACCOUNT_FOLDER_FILES = 50_000;

/**
 * Зібрати шляхи до каскадного видалення рядків: після RPC зв'язок pick → photo_url
 * зникне. Будь-яка помилка збору не блокує право людини видалити акаунт — нічний
 * B3.0b побачить залишки як orphan.
 */
async function collectAccountPhotoPaths(
  db: MeDb,
  storage: MePhotoStorage | undefined,
  userId: string,
): Promise<Set<string>> {
  const paths = new Set<string>();
  try {
    const { data, error } = await db
      .from("mushroom_picks")
      .select("photo_url")
      .eq("user_id", userId);
    if (!error) {
      for (const row of (data ?? []) as Array<{ photo_url?: unknown }>) {
        if (typeof row.photo_url === "string" && row.photo_url) paths.add(row.photo_url);
      }
    }
  } catch {
    // Best effort: видалення акаунта важливіше; orphan прибере нічний прогін.
  }

  if (!storage) return paths;
  try {
    for (let offset = 0; offset < MAX_ACCOUNT_FOLDER_FILES; offset += ACCOUNT_PHOTO_PAGE_SIZE) {
      const { data, error } = await storage.list(userId, {
        limit: ACCOUNT_PHOTO_PAGE_SIZE,
        offset,
        sortBy: { column: "name", order: "asc" },
      });
      if (error || !data) break;
      for (const entry of data) {
        if (entry.id != null && entry.name) paths.add(`${userId}/${entry.name}`);
      }
      if (data.length < ACCOUNT_PHOTO_PAGE_SIZE) break;
    }
  } catch {
    // Не блокуємо account deletion; B3.0b повторить очищення після каскаду.
  }
  return paths;
}

async function removeAccountPhotos(
  storage: MePhotoStorage | undefined,
  paths: Set<string>,
): Promise<void> {
  if (!storage || paths.size === 0) return;
  const all = [...paths];
  let removed = 0;
  let failedBatches = 0;
  for (let offset = 0; offset < all.length; offset += ACCOUNT_PHOTO_REMOVE_BATCH) {
    const batch = all.slice(offset, offset + ACCOUNT_PHOTO_REMOVE_BATCH);
    try {
      const { error } = await storage.remove(batch);
      if (error) failedBatches++;
      else removed += batch.length;
    } catch {
      failedBatches++;
    }
  }
  console.info("[v1-me] account photo cleanup aggregate", {
    collected_objects: all.length,
    removed_objects: removed,
    failed_batches: failedBatches,
  });
}

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-me] ${what} failed:`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

interface UserRow {
  id: string;
  name: string | null;
  handle: string | null;
  handle_changed_at: string | null;
  avatar: Record<string, unknown> | null;
  rating: number;
  total_verified_picks: number;
  home_region_id: number | null;
  extra_region_id?: number | null;
  created_at: string;
  /** Сертифікат знань (B3.10): Грибознавець / Грибний Майстер (ADR-013). */
  knowledge_certified_at?: string | null;
}

async function loadUser(db: MeDb, userId: string): Promise<UserRow> {
  const { data, error } = await db
    .from("users")
    .select("id, name, handle, handle_changed_at, avatar, rating, total_verified_picks, home_region_id, extra_region_id, created_at, knowledge_certified_at")
    .eq("id", userId)
    .maybeSingle();
  if (error) dbFail("users select", error);
  if (!data) throw new HttpError(404, "me_not_found", "Профіль не знайдено");
  return data as UserRow;
}

async function loadRegionLog(db: MeDb, userId: string): Promise<RegionChangeLogRow[]> {
  const { data, error } = await db
    .from("region_change_log")
    .select("source, changed_at")
    .eq("user_id", userId);
  if (error) dbFail("region_change_log select", error);
  return (data ?? []) as RegionChangeLogRow[];
}

/**
 * Чи завантажувала людина офлайн карту хоч раз (подія з v1-me `downloaded: basemap`).
 * Збій читання — як «завантажено»: обмеження зміни області діють (fail closed).
 */
async function hasDownloadedMap(db: MeDb, userId: string): Promise<boolean> {
  const { data, error } = await db
    .from("download_events")
    .select("item")
    .eq("user_id", userId)
    .eq("item", "basemap")
    .maybeSingle();
  if (error) {
    logProviderFailure("error", "[v1-me] download_events select failed:", error);
    return true;
  }
  return data !== null && data !== undefined;
}

async function hasAcceptedTerms(db: MeDb, userId: string): Promise<boolean> {
  const { data, error } = await db
    .from("user_consents")
    .select("doc")
    .eq("user_id", userId)
    .eq("version", CURRENT_TERMS_VERSION);
  if (error) dbFail("user_consents select", error);
  const docs = new Set(((data ?? []) as Array<{ doc: string }>).map((r) => r.doc));
  return CONSENT_DOCS.every((d) => docs.has(d));
}

export async function buildProfile(ctx: MeContext): Promise<Record<string, unknown>> {
  const row = await loadUser(ctx.db, ctx.user.id);

  let homeRegion: { id: number; slug: string; name: string } | null = null;
  if (row.home_region_id !== null) {
    const { data, error } = await ctx.db
      .from("regions")
      .select("id, slug, name")
      .eq("id", row.home_region_id)
      .maybeSingle();
    if (error) dbFail("regions select", error);
    homeRegion = (data as typeof homeRegion) ?? null;
  }

  let extraRegion: typeof homeRegion = null;
  if (row.extra_region_id != null) {
    const { data, error } = await ctx.db.from("regions").select("id, slug, name").eq("id", row.extra_region_id).maybeSingle();
    if (error) dbFail("extra region select", error);
    extraRegion = (data as typeof extraRegion) ?? null;
  }

  const [termsDone, log, mapDownloaded] = await Promise.all([
    hasAcceptedTerms(ctx.db, ctx.user.id),
    loadRegionLog(ctx.db, ctx.user.id),
    homeRegion !== null ? hasDownloadedMap(ctx.db, ctx.user.id) : Promise.resolve(false),
  ]);

  const regionDone = homeRegion !== null;
  // Ім'я й нік — лише в акаунті (Google); гість їх не має (ADR-021 §21.2.1).
  const profileDone = ctx.user.isAnonymous || (row.handle !== null && isValidName(row.name));
  // Область — не крок онбордингу (ADR-016 §16.4): без неї застосунок відкривається, а «Карта» просить її вибрати.
  const nextStep: NextStep = !termsDone
    ? "accept_terms"
    : !profileDone
    ? "profile"
    : "done";
  const change = regionDone
    ? decideRegionChange(log, ctx.now, ctx.proFeatures.includes("region_change_once"), mapDownloaded, ctx.mapOnDevice ?? true)
    : { allowed: true, reason_label: "Оберіть область на вкладці «Карта»" };

  const rating = Number(row.rating);
  // Знахідки — той самий залік, що й для трофеїв (фото на місці, одне місце за день, ≤ 5 на день).
  let finds = Number(row.total_verified_picks);
  if (!ctx.user.isAnonymous) {
    const f = await countFinds(ctx.db, ctx.user.id);
    if (f !== null) finds = f;
  }
  return {
    id: row.id,
    // Гостю — без імені й ніка (старі імена з Google латиницею — до кроку «Профіль» не показуємо).
    name: ctx.user.isAnonymous || !isValidName(row.name) ? null : row.name,
    handle: ctx.user.isAnonymous ? null : row.handle,
    // Готовий аватар; старі гриби й наліпки конструктора — перший «Мандрівник».
    avatar: publicAvatar(row.avatar),
    level: levelOf(rating, !!row.knowledge_certified_at),
    picks: await pickPermissions(ctx),
    handle_change: handleChangeInfo(row, ctx.now),
    rating,
    total_verified_picks: finds,
    home_region: homeRegion,
    extra_region: extraRegion,
    extra_region_active: extraRegion !== null && ctx.proFeatures.includes("second_region"),
    created_at: row.created_at,
    is_guest: ctx.user.isAnonymous,
    is_pro: ctx.proFeatures.length > 0,
    features: ctx.proFeatures,
    // Вибране в магазині (B9.6): фон профілю, поличка трофеїв, значок точок, листівка; без вибраного — стандартне.
    equipped: ctx.user.isAnonymous ? {} : await loadEquipped(ctx.db, ctx.user.id),
    onboarding: {
      region_done: regionDone,
      terms_done: termsDone,
      profile_done: profileDone,
      terms_version: CURRENT_TERMS_VERSION,
      next_step: nextStep,
      next_step_label: NEXT_STEP_LABEL[nextStep],
    },
    region_change: { allowed: change.allowed, reason_label: change.reason_label },
  };
}

/**
 * Чи може користувач зараз створити точку (PROD-001b, ADR-019 §19.10, ADR-018 §18.2). Вирішує та сама
 * SQL-функція can_create_pick, що й при створенні, — клієнт лише показує дозвіл і підказку.
 * Помилка БД не ламає профіль: picks = null (застосунок дізнається з відповіді на створення).
 */
export interface PickPermissions {
  public_allowed: boolean;
  public_hint_label: string | null;
  private_allowed: boolean;
  private_hint_label: string | null;
}

async function canCreatePick(ctx: MeContext, visibility: "private" | "public") {
  const { data, error } = await ctx.db.rpc("can_create_pick", { p_user_id: ctx.user.id, p_visibility: visibility });
  if (error) throw error;
  const row = (Array.isArray(data) ? data[0] : data) as { allowed?: unknown; message?: unknown } | undefined;
  if (!row) throw new Error("can_create_pick: empty result");
  return { allowed: row.allowed === true, message: typeof row.message === "string" ? row.message : null };
}

async function pickPermissions(ctx: MeContext): Promise<PickPermissions | null> {
  try {
    const [priv, pub] = await Promise.all([
      canCreatePick(ctx, "private"),
      ctx.user.isAnonymous
        ? Promise.resolve({ allowed: false, message: "Публічні точки — після входу через Google" })
        : canCreatePick(ctx, "public"),
    ]);
    return {
      public_allowed: pub.allowed,
      public_hint_label: pub.allowed ? null : pub.message,
      private_allowed: priv.allowed,
      private_hint_label: priv.allowed ? null : priv.message,
    };
  } catch (e) {
    logProviderFailure("error", "[v1-me] can_create_pick failed:", e);
    return null;
  }
}

/** Чи можна зараз змінити нік (раз на 30 днів; перший раз — будь-коли). */
function handleChangeInfo(row: UserRow, now: Date): { allowed: boolean; reason_label: string } {
  if (!row.handle || !row.handle_changed_at) return { allowed: true, reason_label: "Нік можна змінити раз на 30 днів" };
  const next = new Date(new Date(row.handle_changed_at).getTime() + HANDLE_CHANGE_DAYS * 86_400_000);
  if (now >= next) return { allowed: true, reason_label: "Нік можна змінити раз на 30 днів" };
  const d = `${String(next.getUTCDate()).padStart(2, "0")}.${String(next.getUTCMonth() + 1).padStart(2, "0")}.${next.getUTCFullYear()}`;
  return { allowed: false, reason_label: `Нік можна буде змінити з ${d}` };
}

async function resolveRegionId(db: MeDb, slug: string): Promise<number> {
  const { data, error } = await db.rpc("find_region_by_slug", { slug_input: slug });
  if (error) dbFail("find_region_by_slug", error);
  const region = (Array.isArray(data) ? data[0] : data) as { id: number } | null | undefined;
  if (!region) throw new HttpError(404, "region_not_found", "Область не знайдено");
  return region.id;
}

export async function updateProfile(ctx: MeContext, input: UpdateMeInput): Promise<void> {
  if (input.extra_region_slug !== undefined) {
    if (!ctx.proFeatures.includes("second_region")) throw new HttpError(403,"pro_required","Додаткова область доступна лише з Pro");
    const id = await resolveRegionId(ctx.db, input.extra_region_slug);
    const {data,error} = await ctx.db.rpc("select_extra_region",{p_user_id:ctx.user.id,p_region_id:id});
    if (error) dbFail("select_extra_region",error);
    if (data === "ok") return;
    if (data === "pro_required") throw new HttpError(403,"pro_required","Додаткова область доступна лише з Pro");
    if (data === "home_region_required") throw new HttpError(409,"home_region_required","Спочатку оберіть свою область");
    if (data === "invalid_extra_region") throw new HttpError(400,"invalid_extra_region","Це ваша основна область");
    if (data === "extra_region_change_not_allowed") throw new HttpError(403,"extra_region_change_not_allowed","Змінити додаткову область можна лише через підтримку");
    if (data === "region_not_found") throw new HttpError(404,"region_not_found","Область не знайдено");
    dbFail("select_extra_region", "unexpected result");
  }
  const patch: Record<string, unknown> = {};
  const personal = input.name !== undefined || input.handle !== undefined || input.avatar !== undefined;
  if (personal && ctx.user.isAnonymous) {
    throw new HttpError(403, "registration_required", "Ім'я, нік і аватар — після входу через Google");
  }
  if (input.name !== undefined) patch.name = input.name;
  if (input.avatar !== undefined) {
    // Лише готовий аватар зі списку, відкритий рівнем (403 avatar_locked з причиною).
    const current = await loadUser(ctx.db, ctx.user.id);
    patch.avatar = validatePresetAvatar(input.avatar, Number(current.rating)) satisfies Avatar;
  }
  if (input.handle !== undefined) {
    const current = await loadUser(ctx.db, ctx.user.id);
    const key = handleKey(input.handle);
    if (current.handle === null || handleKey(current.handle) !== key) {
      const change = handleChangeInfo(current, ctx.now);
      if (!change.allowed) throw new HttpError(409, "handle_change_too_soon", change.reason_label);
      patch.handle_changed_at = ctx.now.toISOString();
    }
    patch.handle = input.handle;
    patch.handle_key = key;
  }

  let logRow: Record<string, unknown> | null = null;
  if (input.home_region_slug !== undefined) {
    const current = await loadUser(ctx.db, ctx.user.id);
    const newId = await resolveRegionId(ctx.db, input.home_region_slug);

    if (current.extra_region_id === newId) throw new HttpError(409,"invalid_extra_region","Це ваша додаткова область. Зверніться до підтримки для зміни.");
    if (current.home_region_id !== newId) {
      let source: RegionChangeSource;
      if (current.home_region_id === null) {
        source = "onboarding";
      } else {
        const [log, mapDownloaded] = await Promise.all([
          loadRegionLog(ctx.db, ctx.user.id),
          hasDownloadedMap(ctx.db, ctx.user.id),
        ]);
        const decision = decideRegionChange(
          log,
          ctx.now,
          ctx.proFeatures.includes("region_change_once"),
          mapDownloaded,
          ctx.mapOnDevice ?? true,
        );
        if (!decision.allowed) {
          throw new HttpError(403, "region_change_not_allowed", decision.reason_label);
        }
        source = decision.source;
      }
      if (source === "pro") {
        // A one-time paid action must not be consumed by a partially failed profile update.
        // Free onboarding keeps its existing combined PATCH contract.
        if (Object.keys(input).some((key) => key !== "home_region_slug" && key !== "map_on_device")) {
          throw new HttpError(400, "invalid_region_change", "Змінюйте область окремо від інших налаштувань профілю.");
        }
        const { data, error } = await ctx.db.rpc("apply_pro_region_change", {
          p_user_id: ctx.user.id, p_old_region_id: current.home_region_id, p_new_region_id: newId,
        });
        if (error) dbFail("apply_pro_region_change", error);
        if (data !== true) throw new HttpError(403, "region_change_not_allowed", "Зміна області недоступна. Оновіть профіль.");
      } else {
        patch.home_region_id = newId;
        logRow = {
          user_id: ctx.user.id,
          old_region_id: current.home_region_id,
          new_region_id: newId,
          source,
          changed_at: ctx.now.toISOString(),
        };
      }
    }
  }

  if (Object.keys(patch).length > 0) {
    const { error } = await ctx.db.from("users").update(patch).eq("id", ctx.user.id);
    if (error && (error as { code?: string }).code === "23505") {
      throw new HttpError(409, "handle_taken", `Нік @${input.handle} уже зайнятий — оберіть інший`);
    }
    if (error) dbFail("users update", error);
  }
  if (logRow) {
    const { error } = await ctx.db.from("region_change_log").insert(logRow);
    if (error) dbFail("region_change_log insert", error);
  }
  if (input.accept_terms_version !== undefined) {
    const rows = CONSENT_DOCS.map((doc) => ({
      user_id: ctx.user.id,
      doc,
      version: input.accept_terms_version,
      accepted_at: ctx.now.toISOString(),
    }));
    const { error } = await ctx.db
      .from("user_consents")
      .upsert(rows, { onConflict: "user_id,doc,version", ignoreDuplicates: true });
    if (error) dbFail("user_consents upsert", error);
  }
}

/** Активувати код запрошення (B9.5). Невдача — не помилка запиту: онбординг не має зриватися через код. */
export async function redeemReferral(ctx: MeContext, code: string): Promise<{ applied: boolean; label: string }> {
  const { data, error } = await ctx.db.rpc("redeem_referral", { p_invitee_id: ctx.user.id, p_code: code });
  if (error) {
    logProviderFailure("error", "[v1-me] redeem_referral failed:", error);
    return { applied: false, label: "Не вдалося прийняти запрошення — спробуйте пізніше" };
  }
  const r = (data ?? {}) as Record<string, unknown>;
  if (r.ok !== true) return { applied: false, label: String(r.message ?? "Код запрошення не знайдено") };
  const who = typeof r.inviter_handle === "string" && r.inviter_handle ? `@${r.inviter_handle}` : "другом, який вас запросив";
  return {
    applied: true,
    label: ctx.user.isAnonymous
      ? `Запрошення від ${who} прийнято. Увійдіть через Google — і ви одразу станете друзями`
      : `Запрошення від ${who} прийнято: ви друзі, а після вашого першого походу обидва отримаєте +10 балів`,
  };
}

/**
 * Завантаження для офлайну завершено → бонус «спор» (record_download, PO 2026-12-06).
 * Збій бонусу не зриває відповідь: завантаження вже на телефоні.
 */
export async function recordDownload(
  ctx: MeContext,
  item: DownloadItem,
): Promise<{ awarded: boolean; amount: number | null; label: string | null }> {
  const { data, error } = await ctx.db.rpc("record_download", { p_user_id: ctx.user.id, p_item: item });
  if (error) {
    logProviderFailure("error", "[v1-me] record_download failed:", error);
    return { awarded: false, amount: null, label: null };
  }
  const r = (data ?? {}) as Record<string, unknown>;
  const amount = typeof r.amount === "number" ? r.amount : null;
  if (r.awarded === true && amount !== null) {
    return { awarded: true, amount, label: `+${sporesLabel(amount)} за ${DOWNLOAD_LABEL[item]}` };
  }
  if (r.guest === true) {
    return {
      awarded: false,
      amount: null,
      label: `Увійдіть через Google — і отримаєте спори за ${DOWNLOAD_LABEL[item]}`,
    };
  }
  return { awarded: false, amount: null, label: null };
}

/** Чи вільний нік — для підказки під полем вводу (остаточно перевіряє унікальний індекс). */
export async function checkHandle(ctx: MeContext, raw: string): Promise<{ handle: string; available: boolean; reason: string | null }> {
  let h: string;
  try {
    h = validateHandle(raw);
  } catch (e) {
    return { handle: raw, available: false, reason: e instanceof HttpError ? e.message : "Некоректний нік" };
  }
  const { data, error } = await ctx.db.from("users").select("id").eq("handle_key", handleKey(h)).limit(1);
  if (error) dbFail("users handle check", error);
  const taken = ((data ?? []) as Array<{ id: string }>).some((r) => r.id !== ctx.user.id);
  return { handle: h, available: !taken, reason: taken ? `Нік @${h} уже зайнятий` : null };
}

export async function handleMe(
  req: Request,
  deps: {
    db: MeDb;
    verify: TokenVerifier;
    now?: () => Date;
    photoStorage?: MePhotoStorage;
  },
): Promise<Response> {
  assertMethod(req, ["GET", "POST", "PATCH", "DELETE"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-me");
  const ctx: MeContext = {
    db: deps.db,
    user,
    now: deps.now ? deps.now() : new Date(),
    proFeatures: [],
  };

  if (req.method === "DELETE") {
    // Спочатку зберігаємо шляхи: RPC каскадно прибере точки й зв'язок з photo_url.
    const photoPaths = await collectAccountPhotoPaths(deps.db, deps.photoStorage, user.id);
    // Видалити акаунт: auth.users → каскадом профіль, точки, ділянки, згоди (вимога Google Play).
    const { error } = await deps.db.rpc("delete_user_account", { p_user_id: user.id });
    if (error) dbFail("delete_user_account", error);
    // Storage — best effort після головної незворотної дії. Помилка не змінює 200;
    // залишок класифікує нічний cleanup як orphan.
    await removeAccountPhotos(deps.photoStorage, photoPaths);
    return ok({ deleted: true }, req);
  }
  const url = new URL(req.url);
  if (req.method === "POST") {
    // дії через POST: подарунок від кота, «анімацію показано», подія від застосунку
    if (/\/v1-me\/cat-gift$/.test(url.pathname)) return ok(await claimCatGift(ctx.db, user), req);
    if (/\/v1-me\/rewards\/seen$/.test(url.pathname)) return ok(await rewardFeedSeen(ctx.db, user, await readJson(req)), req);
    if (/\/v1-me\/milestone$/.test(url.pathname)) return ok(await recordMilestone(ctx.db, user, await readJson(req)), req);
    throw new HttpError(405, "method_not_allowed", "Метод не підтримується");
  }
  const params = url.searchParams;
  const check = params.get("check_handle");
  if (req.method === "GET" && check !== null) return ok(await checkHandle(ctx, check), req);
  if (req.method === "GET" && params.has("avatars")) {
    const row = await loadUser(ctx.db, user.id);
    return ok(avatarChoices(row.avatar, Number(row.rating), user.isAnonymous), req);
  }
  if (req.method === "GET" && params.has("spores")) return ok(await mySpores(ctx.db, user), req);
  if (req.method === "GET" && params.has("cat")) return ok(await catGiftState(ctx.db, user), req);
  if (req.method === "GET" && params.has("rewards")) return ok(await rewardFeed(ctx.db, user), req);
  if (req.method === "GET" && params.has("trophies")) {
    // Трофеї — лише в акаунті (ADR-001: у гостя немає трофеїв). Перерахунок і запис нових — тут.
    if (user.isAnonymous) {
      throw new HttpError(403, "registration_required", "Трофеї — після входу через Google");
    }
    try {
      const r = await refreshTrophies(ctx.db, user.id, ctx.now);
      const titles = new Map(TROPHIES.map((t) => [t.id, t.title]));
      return ok({
        trophies: r.views,
        earned_count: r.earned.size,
        total: TROPHIES.length,
        new_labels: r.fresh.map((id) => `Новий трофей: «${titles.get(id)}»`),
      }, req);
    } catch (e) {
      dbFail("trophies", e);
    }
  }
  // Застосунок каже, чи є на телефоні офлайн карта (ADR-016 §16.4.6): GET — `?map_on_device=0|1`,
  // PATCH — поле `map_on_device`. Без нього (старі збірки) — як раніше: карта є.
  const deviceParam = params.get("map_on_device");
  if (deviceParam === "0") ctx.mapOnDevice = false;
  else if (deviceParam === "1") ctx.mapOnDevice = true;
  if (req.method === "PATCH") {
    const input = validateUpdateMe(await readJson(req));
    ctx.proFeatures = await getProFeatures(ctx.db, user.id);
    if (input.map_on_device !== undefined) ctx.mapOnDevice = input.map_on_device;
    await updateProfile(ctx, input);
    ctx.proFeatures = await getProFeatures(ctx.db, user.id);
    if (input.referral_code !== undefined) {
      const referral = await redeemReferral(ctx, input.referral_code);
      return ok({ ...(await buildProfile(ctx)), referral }, req);
    }
    if (input.downloaded !== undefined) {
      const download_bonus = await recordDownload(ctx, input.downloaded);
      return ok({ ...(await buildProfile(ctx)), download_bonus }, req);
    }
  } else {
    ctx.proFeatures = await getProFeatures(ctx.db, user.id);
  }
  return ok(await buildProfile(ctx), req);
}
