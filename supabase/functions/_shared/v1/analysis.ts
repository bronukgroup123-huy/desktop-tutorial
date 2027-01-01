import {gridCells,shapeExtendedWeather,type Bbox,type GridResult,type ForestCell} from "../forecast/weather-grid.ts";
import { logProviderFailure } from "../log-safe.ts";
import type {CachedSeries} from "../forecast/weather-cache.ts";
import { pointRegion } from "./region-access.ts";
// ============================================================================
// v1-analysis — машинний прогноз: аналіз ділянки (BACKEND_PLAN B2.9, ADR-015)
//
// GET    v1-analysis
//   → 200 { data: { sizes, areas: [{ id, slot, lat, lng, size_km, size_label, label, title, bbox?,
//            usage, last_result?, last_analyzed_at? }], can_create, create_hint_label,
//            slots: [{ slot, state: area|empty|locked, area_id, title, subtitle, locked_label? }],
//            label_max, usage, hint_label } }
// POST   v1-analysis  { lat, lng, size_km: 5 | 10, date?, forest? }   — НОВА ділянка + аналіз
// POST   v1-analysis  { area_id, date?, forest? }                     — повторний аналіз тієї ж ділянки
//   → 200 { data: { area, date, forest, top1, alternative, weather, warnings, usage,
//            days: [{ date, day_label, approximate, level…, top1, alternative, weather }],
//            horizon_days, best_day?, locked_days, locked_label? } }
//   Один аналіз рахує ВСІ дні горизонту (безкоштовно 3, Pro 7, від сьогодні); top1/weather
//   верхнього рівня — для `date` (за замовчуванням сьогодні). Перемикання днів — без запитів.
// GET / POST v1-analysis/feedback — «Знайшли?» після походу (B3.11, trip-feedback.ts)
// DELETE v1-analysis/areas/{id}  → 200 { data: { deleted: true } }
// PUT    v1-analysis/areas/{id}  { label: «Біля Броників» | null }  → 200 { data: { id, label, title } }
// PUT    v1-analysis/areas/{id}/forest  { override: { types, extra } | null, forest?, date? }
//   → 200 { data: { ...як POST, forest_edit } } — уточнення лісу вручну + переаналіз (ADR-015 §15.6)
//
// Правила (ADR-015 §15.1, §15.2, §15.4):
//   * ділянка — тільки у своїй області (`403 outside_home_region`);
//   * ділянку НЕ пересувають: створюють у вільний слот або видаляють і створюють нову.
//     Вільного слоту немає → `409 area_limit_reached`;
//   * безкоштовно: 1 ділянка 5×5 км, базова погода, 5 аналізів на добу;
//   * 10×10 км, до 3 ділянок і дні 4–7 — Pro (`403 pro_required`); далі 7 днів — 422;
//   * ліміт — на слот за добу: «видалити → створити» його не обнуляє;
//     перевищення — `429 analysis_limit_reached` з часом скидання;
//   * останній результат зберігається з ділянкою — вкладка «Прогноз» показує його без
//     повторного списання.
// Що доступно користувачу, каже сервер (`GET` → `sizes[].available`, `can_create`).
// ============================================================================

import { parseEwkbPoint } from "../ewkb.ts";
import type { ForecastResult, ScoredSpecies } from "../forecast/types.ts";
import {
  assertMethod,
  type AuthUser,
  HttpError,
  loadHomeRegionId,
  ok,
  readJson,
  requireHomeRegion,
  requireLimitedUser,
  type TokenVerifier,
} from "../http.ts";
import { forestTypeStyle } from "./forest-styles.ts";
import {
  otherReasonLabel,
  SCENE_LABEL,
  sceneSprouts,
  sunLabel,
  takeLabel,
  weatherBlock,
  weatherScene,
  weatherVerdict,
} from "./forecast-labels.ts";
import { weatherInsight } from "./weather-insight.ts";
import { handleTripFeedback, isFeedbackPath } from "./trip-feedback.ts";
import { dayHazards, dayParts, rainSpans } from "./weather-hours.ts";
import { IDENTIFY } from "./identify-data.ts";
import { type Terrain, terrainLabel } from "../forecast/terrain.ts";
import type { DayRange } from "../forecast/weather.ts";
import { LEVEL_COLOR, LEVEL_LABEL, normalizeLevel, type ProbabilityLevel, shapeSpecies } from "./forecast.ts";

export const ANALYSIS_SIZES = [5, 10] as const;
export type AnalysisSize = (typeof ANALYSIS_SIZES)[number];
/** Розмір, доступний лише в Pro. */
export const PRO_SIZE_KM = 10;
export const FREE_DAILY_LIMIT = 5;
export const PRO_DAILY_LIMIT = 10;
/** Горизонт прогнозу, днів разом із сьогодні (ADR-010): безкоштовно 3, Pro 7. */
export const FREE_HORIZON_DAYS = 3;
export const PRO_HORIZON_DAYS = 7;
export const horizonDays = (pro: boolean) => (pro ? PRO_HORIZON_DAYS : FREE_HORIZON_DAYS);
/** Рейтинг рівня «Слідопит» (ADR-013): з нього — анімація тижня без Pro (рішення PO 2026-11-14). */
export const TRACKER_RATING = 51;
/** Скільки грибів кладемо в кошик мінікарти на день. */
export const MAX_BASKET = 12;
export const WEEK_ANIMATION_LOCKED_LABEL = "Анімація тижня — у Pro або з рівня «Слідопит»";

/** З якого дня від сьогодні прогноз «орієнтовний» (дні 5–7: дощ так далеко прогнозують гірше). */
export const APPROXIMATE_FROM_DAY = 4;
/** Слот єдиної ділянки безкоштовного користувача. */
export const FREE_SLOT = 1;
/** Скільки переважних типів лісу проганяється через рушій прогнозу. */
export const MAX_FOREST_RUNS = 2;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MS = 24 * 60 * 60 * 1000;

export const sizeLabel = (km: number) => `${km}×${km} км`;

/** Менше за це (≈ 1 га) — «лісу в ділянці немає». */
export const MIN_FOREST_KM2 = 0.01;
const MAX_HINT_TYPES = 12;

/**
 * Ліс у ділянці, порахований застосунком із тих самих полігонів, що на карті
 * (файл лісів області, ADR-015 + ліси з OSM). Таблиця `forest_zones` у БД містить
 * лише частину областей — без цієї підказки сервер казав «лісів немає» під
 * видимим лісовим масивом.
 */
export interface ForestHint {
  forestKm2: number;
  types: Array<{ forestType: string | null; km2: number }>;
}

// ─── Уточнення лісу ділянки вручну (ADR-015 §15.6) ──────────────────────────

/** Не частіше 2 уточнень на ділянку за добу (київський час). */
export const FOREST_EDITS_PER_DAY = 2;
/** З уточненням прогноз рахується для до 3 порід (без нього — для 2 переважних типів). */
export const MAX_REFINED_RUNS = 3;

/** Породи, які знає прогноз (правила видів, `SpeciesRule.forestType`). */
export const FOREST_SPECIES = ["pine", "spruce", "oak", "birch", "aspen", "alder", "beech", "hornbeam"] as const;
export type ForestSpecies = (typeof FOREST_SPECIES)[number];

export const SPECIES_LABEL: Record<ForestSpecies, string> = {
  pine: "сосна",
  spruce: "ялина",
  oak: "дуб",
  birch: "береза",
  aspen: "осика",
  alder: "вільха",
  beech: "бук",
  hornbeam: "граб",
};

export const PRESENCE_LABEL = { dominant: "переважає", present: "є місцями" } as const;
export type Presence = keyof typeof PRESENCE_LABEL;

const MAX_OVERRIDE_TYPES = 12;
const MAX_OVERRIDE_EXTRA = 4;

/** Що користувач обрав: породи для типів лісу з карти + породи, яких карта не бачить. */
export interface ForestOverride {
  types: Array<{ forestType: string | null; species: ForestSpecies[] }>;
  extra: Array<{ species: ForestSpecies; presence: Presence }>;
}

const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

/** Список порід і варіантів «присутності» — для вибору в застосунку (лише зі списку). */
export function forestEditOptions(): Record<string, unknown> {
  return {
    species: FOREST_SPECIES.map((code) => ({ code, label: capitalize(SPECIES_LABEL[code]) })),
    presence: (Object.keys(PRESENCE_LABEL) as Presence[]).map((code) => ({ code, label: PRESENCE_LABEL[code] })),
  };
}

function isSpecies(v: unknown): v is ForestSpecies {
  return typeof v === "string" && (FOREST_SPECIES as readonly string[]).includes(v);
}

/** Перевірка уточнення з тіла запиту; `null` — «Скинути до карти». */
export function validateForestOverride(raw: unknown): ForestOverride | null {
  if (raw === null) return null;
  if (typeof raw !== "object" || Array.isArray(raw)) throw validationError("override — об'єкт або null");
  const obj = raw as Record<string, unknown>;
  const typesRaw = obj.types ?? [];
  const extraRaw = obj.extra ?? [];
  if (!Array.isArray(typesRaw) || typesRaw.length > MAX_OVERRIDE_TYPES) {
    throw validationError(`override.types — список до ${MAX_OVERRIDE_TYPES} типів лісу`);
  }
  if (!Array.isArray(extraRaw) || extraRaw.length > MAX_OVERRIDE_EXTRA) {
    throw validationError(`override.extra — до ${MAX_OVERRIDE_EXTRA} порід`);
  }
  const seenTypes = new Set<string>();
  const types = typesRaw.map((t, i) => {
    if (t === null || typeof t !== "object") throw validationError(`override.types[${i}] — об'єкт`);
    const ft = (t as Record<string, unknown>).forest_type;
    if (ft !== null && (typeof ft !== "string" || !FOREST_TYPE_RE.test(ft))) {
      throw validationError(`override.types[${i}].forest_type — код типу лісу або null`);
    }
    const key = String(ft);
    if (seenTypes.has(key)) throw validationError(`override.types[${i}] — тип лісу повторюється`);
    seenTypes.add(key);
    const sp = (t as Record<string, unknown>).species;
    if (!Array.isArray(sp) || sp.length < 1 || sp.length > 2 || !sp.every(isSpecies) || new Set(sp).size !== sp.length) {
      throw validationError(`override.types[${i}].species — 1 або 2 різні породи зі списку`);
    }
    return { forestType: ft as string | null, species: sp as ForestSpecies[] };
  });
  const seenExtra = new Set<string>();
  const extra = extraRaw.map((e, i) => {
    if (e === null || typeof e !== "object") throw validationError(`override.extra[${i}] — об'єкт`);
    const { species, presence } = e as Record<string, unknown>;
    if (!isSpecies(species)) throw validationError(`override.extra[${i}].species — порода зі списку`);
    if (seenExtra.has(species)) throw validationError(`override.extra[${i}] — порода повторюється`);
    seenExtra.add(species);
    if (typeof presence !== "string" || !(presence in PRESENCE_LABEL)) {
      throw validationError(`override.extra[${i}].presence — dominant або present`);
    }
    return { species, presence: presence as Presence };
  });
  if (types.length === 0 && extra.length === 0) {
    throw validationError("override — оберіть хоча б одну породу (або null, щоб скинути до карти)");
  }
  return { types, extra };
}

/** Збережене уточнення з БД (зіпсоване — ігноруємо, щоб аналіз не падав). */
export function parseStoredOverride(raw: unknown): ForestOverride | null {
  if (raw === null || raw === undefined) return null;
  try {
    return validateForestOverride(raw);
  } catch {
    return null;
  }
}

export function overrideToJson(o: ForestOverride): Record<string, unknown> {
  return {
    types: o.types.map((t) => ({ forest_type: t.forestType, species: t.species })),
    extra: o.extra.map((e) => ({ species: e.species, presence: e.presence })),
  };
}

/**
 * Для яких типів лісу рахувати прогноз. Без уточнення — 2 переважні типи з карти.
 * З уточненням — породи замість типів з карти (площа типу ділиться між обраними
 * породами), «переважає» — першою, «є місцями» — після решти; до 3 порід.
 */
export function forestRunTypes(forest: ForestSummary, override: ForestOverride | null): string[] {
  if (!override) {
    return forest.types
      .map((t) => t.forest_type)
      .filter((t): t is string => typeof t === "string" && t.length > 0)
      .slice(0, MAX_FOREST_RUNS);
  }
  const weight = new Map<string, number>();
  const add = (k: string, w: number) => weight.set(k, (weight.get(k) ?? 0) + w);
  for (const t of forest.types) {
    const refined = override.types.find((o) => o.forestType === t.forest_type);
    if (refined) {
      for (const sp of refined.species) add(sp, Number(t.km2) / refined.species.length);
    } else if (t.forest_type) {
      add(t.forest_type, Number(t.km2));
    }
  }
  for (const e of override.extra) add(e.species, e.presence === "dominant" ? Number.POSITIVE_INFINITY : 0);
  return [...weight.entries()].sort((a, b) => b[1] - a[1]).map(([k]) => k).slice(0, MAX_REFINED_RUNS);
}

export function forestEditBlock(used: number, limit = FOREST_EDITS_PER_DAY): Record<string, unknown> {
  return {
    used,
    limit,
    can_edit: used < limit,
    label: used < limit
      ? `Уточнити ліс сьогодні можна ще ${limit - used} ${limit - used === 1 ? "раз" : "рази"}`
      : "Сьогодні ліс уже уточнено двічі. Знову можна завтра.",
  };
}

// ─── Залежності ────────────────────────────────────────────────────────────

export interface AnalysisDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export interface AreaForecastInput {
  lat: number;
  lng: number;
  /** Дні прогнозу "YYYY-MM-DD" (сьогодні…горизонт) — один прогін рушія на тип лісу. */
  dates: string[];
  forestType: string | null;
  homeRegionId: number;
  /** Рельєф і ґрунт ділянки — поправки рушія плодоношення. */
  terrain?: Terrain | null;
  providedWeather?: CachedSeries;
}

export interface AnalysisDeps {
  db: AnalysisDb;
  verify: TokenVerifier;
  /** Прогноз для центру ділянки з заданим типом лісу на кожен день `dates` (у тому ж порядку). */
  forecast: (input: AreaForecastInput) => Promise<ForecastResult[]>;
  /** Діапазони погоди днів 4–7 за ансамблем моделей; немає — без діапазону. */
  ensemble?: (lat: number, lng: number) => Promise<Record<string, DayRange>>;
  /** Рельєф і ґрунт квадрата (Open-Meteo Elevation, SoilGrids); немає — без поправок. */
  terrain?: (lat: number, lng: number, sizeKm: number) => Promise<Terrain>;
  /** Чи є в користувача Pro-аналіз (entitlements, B6.3). До запуску Pro — немає ні в кого. */
  hasAnalysisPro?: (userId: string) => Promise<boolean>;
  hasCompareAreas?: (userId: string) => Promise<boolean>;
  hasWeatherMaps?: (userId:string)=>Promise<boolean>;
  soilTexture?: (lat:number,lng:number)=>Promise<Pick<Terrain,"sand"|"clay"|"soil">>;
  gridWeather?: (lat:number,lng:number,size:number,bbox:Bbox,now:Date,allowFetch:boolean)=>Promise<GridResult>;
  now?: () => Date;
}

function validationError(message: string): HttpError {
  return new HttpError(422, "validation_error", message);
}

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-analysis] ${what} failed:`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

// ─── Час (доба — за київським часом, як у лічильнику БД) ────────────────────

const KYIV_DATE = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Europe/Kyiv",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});
const KYIV_CLOCK = new Intl.DateTimeFormat("en-GB", {
  timeZone: "Europe/Kyiv",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
  hourCycle: "h23",
});

/** Сьогоднішня дата в Києві: "YYYY-MM-DD". */
export function kyivToday(now: Date): string {
  return KYIV_DATE.format(now);
}

/** Година доби в Києві (0–23). */
export function kyivHour(now: Date): number {
  return Number(KYIV_CLOCK.format(now).slice(0, 2));
}

/** Скільки секунд до київської півночі (скидання добового ліміту). */
export function secondsToKyivMidnight(now: Date): number {
  const [h, m, s] = KYIV_CLOCK.format(now).split(":").map(Number);
  return Math.max(1, 24 * 3600 - (h * 3600 + m * 60 + s));
}

// ─── Тіло запиту ───────────────────────────────────────────────────────────

/** Нова ділянка з центром у точці або повторний аналіз збереженої. */
export type AnalysisTarget =
  | { kind: "create"; lat: number; lng: number; sizeKm: AnalysisSize }
  | { kind: "area"; areaId: string; daily?: boolean; weather?: boolean };

export interface AnalysisInput {
  target: AnalysisTarget;
  /** "YYYY-MM-DD" */
  date: string;
  /** Сирий `forest` із тіла — перевіряється, коли відомий розмір ділянки. */
  forestRaw: unknown;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const FOREST_TYPE_RE = /^[a-z_]{1,32}$/;

export function validateForestHint(raw: unknown, sizeKm: number): ForestHint | null {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== "object" || Array.isArray(raw)) throw validationError("forest — об'єкт");
  const obj = raw as Record<string, unknown>;
  const area = sizeKm * sizeKm;
  const num = (v: unknown, what: string) => {
    if (typeof v !== "number" || !Number.isFinite(v) || v < 0 || v > area * 1.05) {
      throw validationError(`${what} — площа від 0 до ${area} км²`);
    }
    return v;
  };
  const forestKm2 = num(obj.forest_km2, "forest.forest_km2");
  if (!Array.isArray(obj.types) || obj.types.length > MAX_HINT_TYPES) {
    throw validationError(`forest.types — список до ${MAX_HINT_TYPES} типів`);
  }
  const types = obj.types.map((t, i) => {
    if (t === null || typeof t !== "object") throw validationError(`forest.types[${i}] — об'єкт`);
    const ft = (t as Record<string, unknown>).forest_type;
    if (ft !== null && (typeof ft !== "string" || !FOREST_TYPE_RE.test(ft))) {
      throw validationError(`forest.types[${i}].forest_type — код типу лісу або null`);
    }
    return { forestType: ft as string | null, km2: num((t as Record<string, unknown>).km2, `forest.types[${i}].km2`) };
  });
  const sum = types.reduce((a, t) => a + t.km2, 0);
  if (sum > area * 1.05) throw validationError("forest.types — сума площ більша за ділянку");
  return { forestKm2: Math.min(forestKm2, area), types: types.sort((a, b) => b.km2 - a.km2) };
}

/** Підставляє ліс із підказки застосунку замість даних БД (межі квадрата — з БД). */
export function applyForestHint(db: ForestSummary, hint: ForestHint | null): ForestSummary {
  if (!hint) return db;
  return {
    bbox: db.bbox,
    area_km2: db.area_km2,
    forest_km2: Math.round(hint.forestKm2 * 100) / 100,
    types: hint.types.filter((t) => t.km2 > 0).map((t) => ({
      forest_type: t.forestType,
      km2: Math.round(t.km2 * 100) / 100,
      stand_age_years: null,
    })),
  };
}

export function validateAnalysisBody(body: unknown, now: Date): AnalysisInput {
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw validationError("Тіло запиту має бути JSON-об'єктом");
  }
  const obj = body as Record<string, unknown>;

  let target: AnalysisTarget;
  if (obj.area_id !== undefined) {
    if (typeof obj.area_id !== "string" || !UUID_RE.test(obj.area_id)) {
      throw validationError("area_id — ідентифікатор ділянки");
    }
    if (obj.lat !== undefined || obj.lng !== undefined || obj.size_km !== undefined) {
      throw validationError("Ділянку не можна змінити: передайте або area_id, або lat/lng/size_km для нової");
    }
    if (obj.refresh !== undefined && obj.refresh !== "daily" && obj.refresh !== "weather") {
      throw validationError("refresh — \"daily\" або \"weather\"");
    }
    target = {
      kind: "area",
      areaId: obj.area_id.toLowerCase(),
      daily: obj.refresh === "daily",
      weather: obj.refresh === "weather",
    };
  } else {
    if (typeof obj.lat !== "number" || !Number.isFinite(obj.lat) || obj.lat < -90 || obj.lat > 90) {
      throw validationError("lat — широта від -90 до 90");
    }
    if (typeof obj.lng !== "number" || !Number.isFinite(obj.lng) || obj.lng < -180 || obj.lng > 180) {
      throw validationError("lng — довгота від -180 до 180");
    }
    if (!(ANALYSIS_SIZES as readonly unknown[]).includes(obj.size_km)) {
      throw validationError("size_km — 5 або 10");
    }
    target = { kind: "create", lat: obj.lat, lng: obj.lng, sizeKm: obj.size_km as AnalysisSize };
  }

  const today = kyivToday(now);
  let date = today;
  if (obj.date !== undefined && obj.date !== null) {
    if (
      typeof obj.date !== "string" || !DATE_RE.test(obj.date) ||
      Number.isNaN(new Date(`${obj.date}T00:00:00Z`).getTime())
    ) {
      throw validationError("date — дата у форматі РРРР-ММ-ДД");
    }
    date = obj.date;
  }
  if (date < today) throw validationError("Дата аналізу не може бути в минулому");

  if (target.kind === "create") validateForestHint(obj.forest, target.sizeKm); // рано — до створення ділянки
  return { target, date, forestRaw: obj.forest };
}

/** На скільки днів `date` пізніше за `today` (обидві — "YYYY-MM-DD"). */
export function daysAhead(date: string, today: string): number {
  return Math.round((Date.parse(`${date}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / DAY_MS);
}

/** Дні горизонту від [today]: ["YYYY-MM-DD", …]. */
export function horizonDates(today: string, count: number): string[] {
  const start = Date.parse(`${today}T00:00:00Z`);
  return Array.from({ length: count }, (_, i) => new Date(start + i * DAY_MS).toISOString().slice(0, 10));
}

const WEEKDAY_SHORT = ["Нд", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"];
const WEEKDAY_FULL = ["неділя", "понеділок", "вівторок", "середа", "четвер", "пʼятниця", "субота"];

/** «Сьогодні», «Завтра», «Сб 16». */
export function dayLabel(date: string, today: string): string {
  const ahead = daysAhead(date, today);
  if (ahead === 0) return "Сьогодні";
  if (ahead === 1) return "Завтра";
  const d = new Date(`${date}T00:00:00Z`);
  return `${WEEKDAY_SHORT[d.getUTCDay()]} ${d.getUTCDate()}`;
}

/** «сьогодні», «завтра», «субота» — для «Найкращий день: …». */
function dayName(date: string, today: string): string {
  const ahead = daysAhead(date, today);
  if (ahead === 0) return "сьогодні";
  if (ahead === 1) return "завтра";
  return WEEKDAY_FULL[new Date(`${date}T00:00:00Z`).getUTCDay()];
}

// ─── Підписи ───────────────────────────────────────────────────────────────

/** Площа українською: «≈ 8,4 км²», «≈ 12 км²». */
export function km2Label(km2: number): string {
  const text = km2 < 10 ? km2.toFixed(1).replace(".", ",") : String(Math.round(km2));
  return `≈ ${text} км²`;
}

export function usageBlock(used: number, limit: number): Record<string, unknown> {
  return { used, limit, label: `Сьогодні: ${used} з ${limit} аналізів` };
}

export function sizeOptions(hasPro: boolean): Array<Record<string, unknown>> {
  return ANALYSIS_SIZES.map((km) => {
    const available = km !== PRO_SIZE_KM || hasPro;
    return {
      size_km: km,
      label: sizeLabel(km),
      available,
      lock_label: available ? null : "Доступно в Pro",
    };
  });
}

interface ForestTypeRow {
  forest_type: string | null;
  km2: number;
  stand_age_years: number | null;
}

export interface ForestSummary {
  bbox: [number, number, number, number];
  area_km2: number;
  forest_km2: number;
  types: ForestTypeRow[];
}

export function shapeForest(f: ForestSummary, override: ForestOverride | null = null): Record<string, unknown> {
  const refined = override !== null;
  return {
    summary_label: f.forest_km2 >= MIN_FOREST_KM2
      ? `Ліс займає ${km2Label(f.forest_km2)} з ${f.area_km2} км² ділянки`
      : "На карті в цій ділянці лісів немає",
    types: f.types.slice(0, 5).map((t) => {
      const style = forestTypeStyle(t.forest_type);
      const species = override?.types.find((o) => o.forestType === t.forest_type)?.species ?? [];
      return {
        forest_type: t.forest_type,
        type_label: style.label,
        type_color: style.color,
        area_label: km2Label(Number(t.km2)),
        age_label: t.stand_age_years ? `~${Math.round(Number(t.stand_age_years))} р.` : null,
        // Уточнення вручну (ADR-015 §15.6): «сосна, ялина · уточнено вами».
        species,
        species_label: species.length > 0 ? `${species.map((s) => SPECIES_LABEL[s]).join(", ")} · уточнено вами` : null,
      };
    }),
    extra: (override?.extra ?? []).map((e) => ({
      species: e.species,
      label: capitalize(SPECIES_LABEL[e.species]),
      presence: e.presence,
      presence_label: `${PRESENCE_LABEL[e.presence]} · уточнено вами`,
    })),
    refined,
    // Уточнення діє лише на цю ділянку; ліс на карті змінюють перевірені тук-туки (ADR-019).
    // Показується у вікні «Уточнити ліс» (не на головному екрані) — тому завжди.
    refine_note_label: "Уточнення діє лише для вашої ділянки. Знайдете тут гриб — зробіть тук-тук, і ліс уточниться для всіх.",
  };
}

// ─── Доступи й ліміти ──────────────────────────────────────────────────────

async function hasPro(deps: AnalysisDeps, user: AuthUser): Promise<boolean> {
  return deps.hasAnalysisPro ? await deps.hasAnalysisPro(user.id) : false;
}

/** Скільки ділянок можна мати: безкоштовно — 1, Pro — до 3 (ADR-015 §15.1). */
export const FREE_MAX_AREAS = 1;
export const PRO_MAX_AREAS = 3;
export const maxAreas = (pro: boolean) => (pro ? PRO_MAX_AREAS : FREE_MAX_AREAS);

export interface AreaRow {
  id: string;
  slot: number;
  size_km: number;
  region_id?: number;
  center: unknown;
  last_result?: unknown;
  last_analyzed_at?: string | null;
  forest_override?: unknown;
  label?: string | null;
  terrain?: Terrain | null;
}

async function loadAreas(db: AnalysisDb, userId: string): Promise<AreaRow[]> {
  const { data, error } = await db
    .from("analysis_areas")
    .select("id, slot, size_km, region_id, center, last_result, last_analyzed_at, forest_override, label, terrain")
    .eq("user_id", userId);
  if (error) dbFail("analysis_areas select", error);
  return ((data ?? []) as AreaRow[]).sort((a, b) => a.slot - b.slot);
}

async function forestEditsToday(db: AnalysisDb, userId: string, areaId: string): Promise<number> {
  const { data, error } = await db.rpc("forest_edits_today", { p_user_id: userId, p_area_id: areaId });
  if (error) dbFail("forest_edits_today", error);
  return Number(data ?? 0);
}

async function usedToday(db: AnalysisDb, userId: string, slot: number): Promise<number> {
  const { data, error } = await db.rpc("analysis_used_today", { p_user_id: userId, p_slot: slot });
  if (error) dbFail("analysis_used_today", error);
  return Number(data ?? 0);
}

function areaCenter(a: AreaRow): { lat: number; lng: number } | null {
  return typeof a.center === "string" ? parseEwkbPoint(a.center) : null;
}

/** Підказка, чи можна створити ще одну ділянку і що для цього зробити. */
export function createHint(count: number, pro: boolean): { can_create: boolean; create_hint_label: string } {
  const max = maxAreas(pro);
  if (count < max) {
    return { can_create: true, create_hint_label: "Торкніться карти, щоб обрати центр нової ділянки" };
  }
  return {
    can_create: false,
    create_hint_label: pro
      ? `У вас уже ${max} ділянки — це максимум. Щоб створити нову, видаліть одну з них у вкладці «Прогноз».`
      : "У вас уже є ділянка. Щоб створити нову, видаліть стару у вкладці «Прогноз». " +
        "У Pro — до 3 ділянок одночасно.",
  };
}

// ─── GET: що доступно і що вже збережено ───────────────────────────────────

/** Максимальна довжина назви ділянки (у клітинці «Прогнозу» вміщується ~24 символи). */
export const AREA_LABEL_MAX = 24;

/** Назва ділянки для клітинки: власна назва грибника або «Ділянка N». */
export function areaTitle(slot: number, label?: string | null): string {
  return label && label.trim() ? label.trim() : `Ділянка ${slot}`;
}

/** Назва від грибника: обрізати пробіли, без керівних символів; порожня або null — скинути. */
export function validateAreaLabel(raw: unknown): string | null {
  if (raw === null || raw === undefined) return null;
  if (typeof raw !== "string") throw validationError("label — назва ділянки (рядок) або null");
  // deno-lint-ignore no-control-regex
  const v = raw.replace(/[\u0000-\u001f\u007f]/g, "").replace(/\s+/g, " ").trim();
  if (!v) return null;
  if ([...v].length > AREA_LABEL_MAX) throw validationError(`Назва ділянки — до ${AREA_LABEL_MAX} символів`);
  return v;
}

/**
 * PUT v1-analysis/push { token, platform, wave_alerts? } — пристрій для сповіщень «Почалась
 * хвиля» (Pro або «Слідопит», ADR-015 §15.8 п.19). Відповідь каже, чи сповіщення доступні.
 */
async function registerPush(req: Request, user: AuthUser, deps: AnalysisDeps): Promise<Response> {
  const body = await readJson(req);
  if (body === null || typeof body !== "object" || Array.isArray(body)) throw validationError("Очікується { token, platform }");
  const b = body as Record<string, unknown>;
  if (typeof b.token !== "string" || b.token.length < 20 || b.token.length > 4096 || /\s/.test(b.token)) {
    throw validationError("token — токен пристрою");
  }
  if (b.platform !== "android" && b.platform !== "ios") throw validationError("platform — android або ios");
  if (b.wave_alerts !== undefined && typeof b.wave_alerts !== "boolean") throw validationError("wave_alerts — true або false");
  const enabled = b.wave_alerts !== false;
  const { error } = await deps.db.rpc("register_push_device", {
    p_user_id: user.id, p_token: b.token, p_platform: b.platform, p_wave_alerts: enabled,
  });
  if (error) dbFail("register_push_device", error);
  const allowed = (await hasPro(deps, user)) || (await loadRating(deps.db, user.id)) >= TRACKER_RATING;
  return ok({
    registered: true,
    wave_alerts: enabled,
    allowed,
    locked_label: allowed ? null : WAVE_ALERTS_LOCKED_LABEL,
  }, req);
}

export const WAVE_ALERTS_LOCKED_LABEL = "Сповіщення про хвилі — у Pro або з рівня «Слідопит»";

/**
 * Аналіз ділянки для щоденних сповіщень (v1-wave-alerts): сьогоднішній збережений результат,
 * або безкоштовне щоденне оновлення. `null` — ділянку неможливо проаналізувати.
 */
export async function alertAnalysis(
  deps: AnalysisDeps,
  userId: string,
  row: AreaRow,
  now: Date,
): Promise<{ data: Record<string, unknown>; allowed: boolean } | null> {
  const point = areaCenter(row);
  if (!point) return null;
  let regionId: number;
  try { regionId = await pointRegion(deps.db, userId, point.lat, point.lng); }
  catch (e) { if (e instanceof HttpError && [403,404,409].includes(e.status)) return null; throw e; }
  const user: AuthUser = { id: userId, isAnonymous: false };
  const pro = await hasPro(deps, user);
  if (!pro && (row.slot > FREE_MAX_AREAS || row.size_km === PRO_SIZE_KM)) return null;
  const rating = await loadRating(deps.db, userId);
  const allowed = pro || rating >= TRACKER_RATING;
  if (!dailyRefreshAllowed(row, now) && row.last_result && typeof row.last_result === "object") {
    return { data: row.last_result as Record<string, unknown>, allowed };
  }
  const limit = pro ? PRO_DAILY_LIMIT : FREE_DAILY_LIMIT;
  const used = await usedToday(deps.db, userId, row.slot);
  const area: AreaRef = { id: row.id, slot: row.slot, lat: point.lat, lng: point.lng, sizeKm: row.size_km, terrain: row.terrain ?? null };
  const data = await analyzeArea(
    deps, area, regionId, { date: kyivToday(now), now, pro, rating, userId }, undefined,
    parseStoredOverride(row.forest_override), usageBlock(used, limit),
  );
  const saved = await deps.db.rpc("save_analysis_result_guarded", { p_user_id: userId, p_area_id: row.id, p_result: data });
  if (saved.error) { if ((saved.error as {message?: string}).message === "pro_required") return null; dbFail("save_analysis_result_guarded",saved.error); }
  return { data, allowed };
}

/** Ділянки користувача (для v1-wave-alerts). */
export const loadUserAreas = (db: AnalysisDb, userId: string) => loadAreas(db, userId);

/** PUT v1-analysis/areas/{id} { label } — підписати ділянку («Біля Броників»). */
async function renameArea(req: Request, user: AuthUser, deps: AnalysisDeps, areaId: string): Promise<Response> {
  if (!UUID_RE.test(areaId)) throw new HttpError(404, "not_found", "Ділянку не знайдено");
  const body = await readJson(req);
  if (body === null || typeof body !== "object" || Array.isArray(body) || !("label" in body)) {
    throw validationError("Очікується { label: «назва» | null }");
  }
  const label = validateAreaLabel((body as Record<string, unknown>).label);
  const { data, error } = await deps.db
    .from("analysis_areas")
    .update({ label })
    .eq("id", areaId)
    .eq("user_id", user.id)
    .select("id, slot")
    .maybeSingle();
  if (error) dbFail("analysis_areas update", error);
  if (!data) throw new HttpError(404, "not_found", "Ділянку не знайдено. Можливо, її видалено.");
  const row = data as { id: string; slot: number };
  return ok({ id: row.id, label, title: areaTitle(Number(row.slot), label) }, req);
}

/** Клітинок ділянок у «Прогнозі» — стільки, скільки максимум у Pro. */
export const AREA_SLOTS = PRO_MAX_AREAS;
export const SLOT_LOCKED_LABEL = "Ще 2 ділянки — у Pro";
export const SLOT_EMPTY_LABEL = "Нова ділянка";

/** Три клітинки ділянок: зайнята / вільна / під замком Pro (ADR-015 §15.9). */
export function slotsBlock(areas: Array<{ id: string; slot: number; label?: string | null; size_km: number }>, pro: boolean) {
  const out = [];
  for (let slot = 1; slot <= AREA_SLOTS; slot++) {
    const a = areas.find((x) => x.slot === slot);
    if (a) {
      out.push({ slot, state: "area", area_id: a.id, title: areaTitle(slot, a.label), subtitle: sizeLabel(a.size_km) });
    } else if (slot <= maxAreas(pro)) {
      out.push({ slot, state: "empty", area_id: null, title: SLOT_EMPTY_LABEL, subtitle: null });
    } else {
      out.push({ slot, state: "locked", area_id: null, title: `Ділянка ${slot}`, subtitle: null, locked_label: SLOT_LOCKED_LABEL });
    }
  }
  return out;
}

async function getOverview(req: Request, user: AuthUser, deps: AnalysisDeps): Promise<Response> {
  const pro = await hasPro(deps, user);
  const limit = pro ? PRO_DAILY_LIMIT : FREE_DAILY_LIMIT;
  let areas = await loadAreas(deps.db, user.id);
  // Ділянка без прогнозу могла лишитись від розрахунку, що обірвався: вона не має займати місця нової.
  if (areas.some((a) => !a.last_result)) {
    const swept = await deps.db.rpc("analysis_sweep", { p_user_id: user.id });
    if (swept.error) logProviderFailure("warn", "[v1-analysis] sweep failed:", swept.error);
    else areas = await loadAreas(deps.db, user.id);
  }

  const shaped = [];
  for (const a of areas) {
    const point = areaCenter(a);
    if (!point) continue;
    shaped.push({
      id: a.id,
      slot: a.slot,
      lat: point.lat,
      lng: point.lng,
      size_km: a.size_km,
      region_id: a.region_id ?? null,
      size_label: sizeLabel(a.size_km),
      label: a.label ?? null,
      title: areaTitle(a.slot, a.label),
      usage: usageBlock(await usedToday(deps.db, user.id, a.slot), limit),
      last_result: a.last_result ?? null,
      last_analyzed_at: a.last_analyzed_at ?? null,
      forest_override: (() => {
        const o = parseStoredOverride(a.forest_override);
        return o ? overrideToJson(o) : null;
      })(),
      forest_edit: forestEditBlock(await forestEditsToday(deps.db, user.id, a.id)),
    });
  }

  return ok({
    sizes: sizeOptions(pro),
    areas: shaped,
    ...createHint(areas.length, pro),
    slots: slotsBlock(areas, pro),
    label_max: AREA_LABEL_MAX,
    // Зворотна сумісність: ліміт першої ділянки (старі збірки застосунку).
    usage: shaped[0]?.usage ?? usageBlock(0, limit),
    hint_label: "Торкніться карти, щоб обрати центр ділянки",
    forest_edit_options: forestEditOptions(),
    compare_dates: pro ? horizonDates(kyivToday(deps.now?.() ?? new Date()), PRO_HORIZON_DAYS) : [],
  }, req);
}

// ─── DELETE: видалити ділянку ──────────────────────────────────────────────

async function deleteArea(req: Request, user: AuthUser, deps: AnalysisDeps, areaId: string): Promise<Response> {
  if (!UUID_RE.test(areaId)) throw new HttpError(404, "not_found", "Ділянку не знайдено");
  const { data, error } = await deps.db.rpc("delete_analysis_area", { p_user_id: user.id, p_area_id: areaId });
  if (error) dbFail("delete_analysis_area", error);
  if (data !== true) throw new HttpError(404, "not_found", "Ділянку не знайдено");
  return ok({ deleted: true }, req);
}

// ─── POST: аналіз ──────────────────────────────────────────────────────────

interface Candidate {
  species: ScoredSpecies;
  forestType: string | null;
}

/** Найкращий вид і альтернатива серед прогонів для різних типів лісу ділянки. */
export function pickBest(
  runs: Array<{ forestType: string | null; result: ForecastResult }>,
): { top1: Candidate | null; alternative: Candidate | null } {
  const all: Candidate[] = [];
  for (const run of runs) {
    for (const species of [run.result.top1, run.result.alternative]) {
      if (species) all.push({ species, forestType: run.forestType });
    }
  }
  all.sort((a, b) => b.species.score - a.species.score); // score — лише для порядку, у відповідь не йде
  const top1 = all[0] ?? null;
  const alternative = top1
    ? all.find((c) => c.species.mushroom_type !== top1.species.mushroom_type) ?? null
    : null;
  return { top1, alternative };
}

function shapeCandidate(c: Candidate | null, result: ForecastResult): Record<string, unknown> | null {
  if (!c) return null;
  const shaped = shapeSpecies(c.species, result.weather, { identify: false });
  if (!shaped) return null;
  return { ...shaped, forest_label: c.forestType ? forestTypeStyle(c.forestType).label : null };
}


/** День у межах горизонту: безкоштовно — сьогодні + 2 дні, Pro — сьогодні + 6 днів. */
function assertInHorizon(date: string, today: string, pro: boolean): void {
  const ahead = daysAhead(date, today);
  if (ahead >= PRO_HORIZON_DAYS) {
    throw validationError(`Прогноз доступний на ${PRO_HORIZON_DAYS} днів, від сьогодні`);
  }
  if (!pro && ahead >= FREE_HORIZON_DAYS) {
    throw new HttpError(403, "pro_required", `Прогноз далі ніж на ${FREE_HORIZON_DAYS} дні доступний у Pro.`);
  }
}



/**
 * Версія результату аналізу: змінюється, коли у відповіді з'являються нові дані (сцена погоди,
 * «як відрізнити»…). Збережений результат старішої версії оновлюється безкоштовно.
 */
export const RESULT_VERSION = 6;

/** Погоду збереженого прогнозу можна безкоштовно оновити раз на 3 години (рішення PO 2026-11-17). */
export const WEATHER_REFRESH_MS = 3 * 60 * 60 * 1000;

/** Коли погоду збереженого результату вже можна оновлювати: `weather_as_of` + 3 год. */
export function weatherFreshUntil(asOf: Date): string {
  return new Date(asOf.getTime() + WEATHER_REFRESH_MS).toISOString();
}

/** Чи минуло 3 години від погоди збереженого результату (немає позначки — від останнього аналізу). */
export function weatherRefreshAllowed(row: { last_result?: unknown; last_analyzed_at?: string | null }, now: Date): boolean {
  const asOf = (row.last_result as { weather_as_of?: unknown } | null)?.weather_as_of;
  const from = typeof asOf === "string" ? asOf : row.last_analyzed_at;
  if (!from) return true;
  const t = new Date(from).getTime();
  return !Number.isFinite(t) || now.getTime() - t >= WEATHER_REFRESH_MS;
}

/**
 * Оновлення лише погоди збереженого прогнозу: у днях — блок погоди (сцена, частини доби,
 * опади по годинах), «Розширені дані погоди» й позначка часу; гриби, рівні, кошик, вікно хвилі
 * й «молоді гриби» біля маскота — як були.
 */
export function mergeWeather(
  stored: Record<string, unknown>,
  fresh: Record<string, unknown>,
  now: Date,
): Record<string, unknown> {
  const freshDays = new Map<string, Record<string, unknown>>();
  for (const d of (fresh.days as Array<Record<string, unknown>> | undefined) ?? []) freshDays.set(String(d.date), d);
  const patch = (day: Record<string, unknown>) => {
    const f = freshDays.get(String(day.date));
    const oldW = day.weather as Record<string, unknown> | null | undefined;
    const newW = f?.weather as Record<string, unknown> | null | undefined;
    if (!newW) return day;
    return { ...day, weather: { ...newW, sprouts: oldW?.sprouts ?? newW.sprouts } };
  };
  const days = ((stored.days as Array<Record<string, unknown>> | undefined) ?? []).map(patch);
  const selected = days.find((d) => d.date === stored.date);
  const storedInsight = stored.weather_insight as Record<string, unknown> | null | undefined;
  const freshInsight = fresh.weather_insight as Record<string, unknown> | null | undefined;
  return {
    ...stored,
    days,
    weather: selected ? selected.weather : stored.weather,
    weather_insight: freshInsight ? { ...freshInsight, wave: storedInsight?.wave ?? null } : storedInsight ?? null,
    weather_as_of: now.toISOString(),
    weather_fresh_until: weatherFreshUntil(now),
  };
}

/**
 * Щоденне оновлення збереженої ділянки — без списання аналізу (рішення PO 2026-11-15): раз
 * на добу (київську), або коли збережений результат старішої версії.
 */
export function dailyRefreshAllowed(row: { last_result?: unknown; last_analyzed_at?: string | null }, now: Date): boolean {
  if (!row.last_analyzed_at) return true;
  const last = kyivToday(new Date(row.last_analyzed_at));
  if (last < kyivToday(now)) return true;
  const version = (row.last_result as { result_version?: unknown } | null)?.result_version;
  return typeof version !== "number" || version < RESULT_VERSION;
}

async function runAnalysis(
  req: Request,
  user: AuthUser,
  deps: AnalysisDeps,
  now: Date,
): Promise<Response> {
  const input = validateAnalysisBody(await readJson(req), now);

  // Тільки у своїй області (ADR-015 §15.2) — і в Pro також.
  requireHomeRegion(await loadHomeRegionId(deps.db, user.id));
  let regionId: number;
  const pro = await hasPro(deps, user);
  assertInHorizon(input.date, kyivToday(now), pro);
  const limit = pro ? PRO_DAILY_LIMIT : FREE_DAILY_LIMIT;
  const areas = await loadAreas(deps.db, user.id);

  let area: AreaRef;
  let op: Operation;
  let used: number;
  let override: ForestOverride | null = null;

  if (input.target.kind === "area") {
    // Повторний аналіз збереженої ділянки — центр і розмір незмінні.
    const areaId = input.target.areaId;
    const row = areas.find((a) => a.id === areaId);
    const point = row ? areaCenter(row) : null;
    if (!row || !point) throw new HttpError(404, "not_found", "Ділянку не знайдено. Можливо, її видалено.");
    if (!pro && (row.size_km === PRO_SIZE_KM || row.slot > FREE_MAX_AREAS)) {
      throw new HttpError(403, "pro_required", "Ця ділянка доступна в Pro. Безкоштовно — одна ділянка 5×5 км.");
    }
    regionId = await pointRegion(deps.db, user.id, point.lat, point.lng);
    const stored = row.last_result && typeof row.last_result === "object"
      ? row.last_result as Record<string, unknown>
      : null;
    if (input.target.weather && stored && !dailyRefreshAllowed(row, now)) {
      // Лише погода — безкоштовно, раз на 3 години; гриби дня лишаються як були.
      if (!weatherRefreshAllowed(row, now)) {
        throw new HttpError(409, "already_fresh", "Погоду вже оновлено — наступне оновлення за кілька годин.");
      }
      const ref: AreaRef = { id: row.id, slot: row.slot, lat: point.lat, lng: point.lng, sizeKm: row.size_km, terrain: row.terrain ?? null };
      let data: Record<string, unknown>;
      try {
        const rating = await loadRating(deps.db, user.id);
        const fresh = await analyzeArea(
          deps, ref, regionId, { date: kyivToday(now), now, pro, rating }, input.forestRaw,
          parseStoredOverride(row.forest_override), {},
        );
        data = mergeWeather(stored, fresh, now);
      } catch (err) {
        if (err instanceof HttpError) throw err;
        logProviderFailure("error", "[v1-analysis] weather refresh failed:", err);
        throw new HttpError(500, "internal_error", "Не вдалося оновити погоду. Спробуйте пізніше.");
      }
      const saved = await deps.db.rpc("save_analysis_result_guarded", { p_user_id: user.id, p_area_id: row.id, p_result: data });
      if (saved.error) {
        if ((saved.error as {message?: string}).message === "pro_required") throw new HttpError(403,"pro_required","Ділянка більше не доступна для аналізу");
        dbFail("save_analysis_result_guarded",saved.error);
      }
      return ok(data, req);
    }
    if (input.target.daily || input.target.weather) {
      // Щоденне оновлення — безкоштовно, але не частіше разу на добу.
      if (!dailyRefreshAllowed(row, now)) {
        throw new HttpError(409, "already_fresh", "Прогноз ділянки вже оновлено сьогодні.");
      }
      used = await usedToday(deps.db, user.id, row.slot);
      op = await beginAnalysis(deps, user.id, row, null, now);
    } else {
      op = await beginAnalysis(deps, user.id, row, limit, now);
      used = op.used!;
    }
    area = { id: row.id, slot: row.slot, lat: point.lat, lng: point.lng, sizeKm: row.size_km, terrain: row.terrain ?? null };
    override = parseStoredOverride(row.forest_override);
  } else {
    const t = input.target;
    regionId = await pointRegion(deps.db, user.id, t.lat, t.lng);
    if (t.sizeKm === PRO_SIZE_KM && !pro) {
      throw new HttpError(403, "pro_required", "Ділянка 10×10 км доступна в Pro. Безкоштовно — ділянка 5×5 км.");
    }
    // Чи є вільне місце, вирішує база — після прибирання обірваних розрахунків. Ділянка й списання за її слот — одна
    // транзакція, тож паралельний запит нічого не плутає.
    const created = await startOperation(deps, user.id, "analysis_begin_new", {
      p_max_slots: maxAreas(pro),
      p_lat: t.lat,
      p_lng: t.lng,
      p_size_km: t.sizeKm,
      p_region_id: regionId,
      p_limit: limit,
    });
    if (created.error) {
      if ((created.error as {message?: string}).message === "analysis_limit_reached") throw analysisLimitReached(limit, now);
      if ((created.error as {message?: string}).message === "outside_home_region") throw new HttpError(403,"outside_home_region","Ділянка поза доступними областями");
      dbFail("analysis_begin_new", created.error);
    }
    const row = created.row;
    if (!row?.id) {
      throw new HttpError(409, "area_limit_reached", createHint(maxAreas(pro), pro).create_hint_label);
    }
    area = { id: row.id, slot: Number(row.slot), lat: t.lat, lng: t.lng, sizeKm: t.sizeKm };
    used = Number(row.used);
    op = { id: created.op, slot: area.slot, used };
  }

  let data: Record<string, unknown> | null = null;
  try {
    const rating = await loadRating(deps.db, user.id);
    data = await analyzeArea(deps, area, regionId, { date: input.date, now, pro, rating, userId: user.id }, input.forestRaw, override, usageBlock(used, limit));
    // Останній результат — разом із ділянкою (вкладка «Прогноз», інші пристрої) і разом із позначкою «готово».
    const saved = await deps.db.rpc("analysis_finish", { p_op: op.id, p_user_id: user.id, p_result: data });
    if (saved.error) {
        if ((saved.error as {message?: string}).message === "pro_required") throw new HttpError(403,"pro_required","Ділянка більше не доступна для аналізу");
        dbFail("analysis_finish",saved.error);
      }
    return ok(data, req);
  } catch (err) {
    // Розрахунок не вдався — списаний аналіз повертаємо, нової ділянки без результату не лишаємо: інакше повторна
    // спроба впреться в ліміт ділянок. Якщо ж результат збережено, а загубилась лише відповідь, — він і є відповіддю.
    if (await cancelOperation(deps, user.id, op.id) === "done" && data) return ok(data, req);
    if (err instanceof HttpError) throw err;
    logProviderFailure("error", "[v1-analysis] analysis failed:", err);
    throw new HttpError(500, "internal_error", "Не вдалося виконати аналіз. Спробуйте ще раз.");
  }
}

/** Погоди немає на жоден день — прогнозу немає з чого рахувати: 503, а списаний аналіз повертається. */
export function assertWeather(results: ForecastResult[]): void {
  if (results.length === 0 || !results.every((r) => r.weather?.source === "unavailable")) return;
  throw new HttpError(
    503,
    "weather_unavailable",
    "Дані погоди зараз недоступні, тому прогноз не пораховано. Аналіз не списано — спробуйте за кілька хвилин.",
    { "Retry-After": "300" },
  );
}

interface AreaRef {
  id: string;
  slot: number;
  lat: number;
  lng: number;
  sizeKm: number;
  terrain?: Terrain | null;
}

/** Розрахунок аналізу ділянки (без списань і збереження). */
async function analyzeArea(
  deps: AnalysisDeps,
  area: AreaRef,
  regionId: number,
  when: { date: string; now: Date; pro: boolean; rating?: number; userId?: string },
  forestRaw: unknown,
  override: ForestOverride | null,
  usage: Record<string, unknown>,
  onSelected?: (day: AnalyzedDay) => void,
): Promise<Record<string, unknown>> {
  const forestHint = validateForestHint(forestRaw, area.sizeKm);
  const forestRes = await deps.db.rpc("analyze_area_forest", {
    p_region_id: regionId,
    p_lat: area.lat,
    p_lng: area.lng,
    p_size_km: area.sizeKm,
  });
  if (forestRes.error || !forestRes.data) dbFail("analyze_area_forest", forestRes.error ?? "empty result");
  const forest = applyForestHint(forestRes.data as ForestSummary, forestHint);
  const hasForest = forest.forest_km2 >= MIN_FOREST_KM2;

  // Дні горизонту від сьогодні: один прогін рушія на тип лісу рахує всі дні.
  const today = kyivToday(when.now);
  const dates = horizonDates(today, horizonDays(when.pro));
  const locked = when.pro ? [] : horizonDates(today, PRO_HORIZON_DAYS).slice(dates.length);

  // Прогноз для переважних типів лісу (з уточненням — для обраних порід); лісів немає — лише погода.
  // Рельєф і ґрунт — один раз на ділянку (далі — збережені з нею).
  const grid = when.pro && deps.gridWeather ? await deps.gridWeather(area.lat,area.lng,area.sizeKm,forest.bbox as Bbox,when.now,true) : undefined;
  let terrain = area.terrain ?? grid?.terrain ?? null;
  if (!area.terrain && grid && deps.soilTexture) {
    try {
      const soil=await deps.soilTexture(area.lat,area.lng);
      terrain={elevation:null,relief:null,reliefRange:null,fetchedAt:when.now.toISOString(),...terrain,...soil};
      if (when.userId&&(terrain.relief||terrain.soil)) {
        const saved=await deps.db.rpc("save_area_terrain",{p_user_id:when.userId,p_area_id:area.id,p_terrain:terrain});
        if (saved.error) console.warn("[v1-analysis] terrain cache unavailable");
      }
    } catch { /* use grid elevation when soil provider is unavailable */ }
  }
  if (!terrain && deps.terrain && !grid) {
    try {
      terrain = await deps.terrain(area.lat, area.lng, area.sizeKm);
      if (when.userId && (terrain.relief || terrain.soil)) {
        const saved = await deps.db.rpc("save_area_terrain", { p_user_id: when.userId, p_area_id: area.id, p_terrain: terrain });
        if (saved.error) logProviderFailure("warn", "[v1-analysis] save_area_terrain failed:", saved.error);
      }
    } catch (err) {
      logProviderFailure("warn", "[v1-analysis] terrain failed:", err);
      terrain = null;
    }
  }

  const forestTypes = forestRunTypes(forest, override);
  const runTypes: Array<string | null> = forestTypes.length > 0 ? forestTypes : [null];
  const runs: Array<{ forestType: string | null; results: ForecastResult[] }> = [];
  for (const forestType of runTypes) {
    const results = await deps.forecast({ lat: area.lat, lng: area.lng, dates, forestType, homeRegionId: regionId, terrain, ...(grid ? {providedWeather:grid.center}: {}) });
    assertWeather(results);
    if (results.length !== dates.length) throw new Error(`forecast returned ${results.length} days, expected ${dates.length}`);
    runs.push({ forestType, results });
  }

  // Дні 4–7 (Pro): діапазон погоди за ансамблем моделей — чесне «орієнтовно».
  const ranges = deps.ensemble && dates.some((d) => daysAhead(d, today) >= APPROXIMATE_FROM_DAY)
    ? await deps.ensemble(area.lat, area.lng).catch(() => ({} as Record<string, DayRange>))
    : {};
  const days = dates.map((date, i) => {
    const dayRuns = runs.map((r) => ({ forestType: r.forestType, result: r.results[i] }));
    return analyzeDay(date, today, dayRuns, hasForest, ranges[date]);
  });
  const selected = days[Math.max(0, dates.indexOf(when.date))];
  onSelected?.(selected);

  const data: Record<string, unknown> = {
    area: {
      id: area.id,
      slot: area.slot,
      lat: area.lat,
      lng: area.lng,
      size_km: area.sizeKm,
      region_id: regionId,
      size_label: sizeLabel(area.sizeKm),
      bbox: forest.bbox,
    },
    date: selected.view.date,
    forest: { ...shapeForest(forest, override), terrain_label: terrainLabel(terrain) },
    top1: selected.view.top1,
    alternative: selected.view.alternative,
    weather: selected.view.weather,
    warnings: selected.view.warnings,
    usage,
    days: days.map((d) => d.view),
    horizon_days: dates.length,
    best_day: bestDay(days, today),
    locked_days: locked.map((date) => ({ date, day_label: dayLabel(date, today) })),
    locked_label: locked.length > 0 ? `Ще ${locked.length} дні прогнозу — у Pro` : null,
    basket: selected.view.basket,
    others: selected.view.others,
    week_animation: weekAnimation(when.pro, when.rating ?? 0),
    // «Розширені дані погоди»: дощ → гриби, що сталося, шкали, що далі.
    result_version: RESULT_VERSION,
    // «Як відрізнити» — один раз на вид (не в кожному дні).
    identify: identifyFor(days.map((d) => d.view)),
    weather_insight: weatherInsight(
      runs[0].results, today, days[0]?.topSpecies ?? null, (d) => dayLabel(d, today), kyivHour(when.now),
    ),
    // Погоду можна безкоштовно оновлювати раз на 3 години (`refresh: "weather"`).
    weather_as_of: when.now.toISOString(),
    weather_fresh_until: weatherFreshUntil(when.now),
  };
  if (when.userId) {
    // Прогноз сьогоднішнього дня — в історію (звірка зі знахідками, калібрування).
    const todayView = days[dates.indexOf(today)]?.view;
    if (todayView) {
      const species = (todayView.basket ?? []).map((b) => String(b.mushroom_type));
      const saved = await deps.db.rpc("save_analysis_history", {
        p_user_id: when.userId, p_area_id: area.id, p_day: today, p_species: species,
      });
      if (saved.error) logProviderFailure("warn", "[v1-analysis] save_analysis_history failed:", saved.error);
    }
    data.finds = await areaFinds(deps, when.userId, area.id, today, dates.length);
  }
  if (selected.view.no_data_reason) data.no_data_reason = selected.view.no_data_reason;
  return data;
}

interface AnalyzedDay {
  view: Record<string, unknown> & {
    date: string; top1: unknown; alternative: unknown; weather: unknown; warnings: string[];
    no_data_reason: string | null; basket: Array<Record<string, unknown>>; others: Array<Record<string, unknown>>;
  };
  /** Внутрішній порядок для «найкращого дня» — у відповідь не йде. */
  bestScore: number | null;
  /** Найкращий вид дня (внутрішнє: вікно хвилі в «Розширених даних погоди»). */
  topSpecies: ScoredSpecies | null;
  level: ProbabilityLevel;
}

/** Один день смужки: найкращий вид і альтернатива серед типів лісу, погода дня. */
function analyzeDay(
  date: string,
  today: string,
  runs: Array<{ forestType: string | null; result: ForecastResult }>,
  hasForest: boolean,
  range?: DayRange,
): AnalyzedDay {
  const first = runs[0].result;
  // Лісу немає — лісові види не прогнозуємо (узгоджено з «лісів немає»).
  const best = hasForest ? pickBest(runs) : { top1: null, alternative: null };
  const top1 = shapeCandidate(best.top1, first);
  const level = top1 ? normalizeLevel(String(top1.level)) : "no_data";
  const ahead = daysAhead(date, today);
  const approximate = ahead >= APPROXIMATE_FROM_DAY;
  const w = weatherBlock(first.weather);
  const verdict = weatherVerdict(first.weather);
  const dayW = first.weather?.day;
  const scene = dayW ? weatherScene(dayW, first.weather) : null;
  return {
    view: {
      date,
      day_label: dayLabel(date, today),
      approximate,
      approximate_label: approximate ? "Орієнтовно: погоду так далеко прогнозують менш точно" : null,
      level,
      level_label: LEVEL_LABEL[level],
      level_short_label: LEVEL_SHORT_LABEL[level],
      level_color: LEVEL_COLOR[level],
      top1,
      alternative: shapeCandidate(best.alternative, first),
      // Безкоштовно — базова погода: температура, вологість, опади (ADR-015 §15.1).
      weather: w
        ? {
          icon: scene ? sceneIcon(scene) : w.icon,
          day_label: dayW ? `${Math.round(dayW.tempMin)}…${Math.round(dayW.tempMax)}°, ${dayRainLabel(dayW.rain)}` : null,
          temp_label: w.temp_label,
          humidity_label: w.humidity_label,
          rain_label: w.rain_label,
          // Що це означає для грибів — одне речення й тон.
          verdict_label: verdict?.label ?? null,
          verdict_tone: verdict?.tone ?? null,
          // Анімована сцена з грибом-маскотом: погода дня + молоді гриби за стадією хвилі.
          scene,
          scene_label: scene ? SCENE_LABEL[scene] : null,
          sprouts: sceneSprouts(best.top1?.species.fruiting),
          // Дні 4–7: «Різні моделі: опади 2–11 мм, 3…10°».
          range_label: approximate && range ? rangeLabel(range) : null,
          // «Коли їхати»: схід / захід сонця і що взяти.
          sun_label: dayW ? sunLabel(dayW) : null,
          take_label: dayW ? takeLabel(dayW, first.weather) : null,
          // По годинах (дні прогнозу): ніч / ранок / день / вечір і коли саме опади.
          parts: dayW ? dayParts(dayW, first.weather) : [],
          rain_spans: dayW ? rainSpans(dayW) : [],
          dry_rest_label: "Далі сьогодні без опадів",
          // Небезпечна погода для вкладки «Безпека»: гроза з годинами, спека, мороз.
          hazards: dayW ? dayHazards(dayW) : [],
        }
        : null,
      warnings: [...new Set(runs.flatMap((r) => r.result.warnings))],
      basket: hasForest ? basketOf(runs) : [],
      // «Інші гриби сезону» — після натискання кнопки (рішення PO 2026-11-15).
      others: hasForest ? othersOf(runs) : [],
      no_data_reason: !hasForest ? NO_FOREST_REASON : !best.top1 && first.noDataReason ? first.noDataReason : null,
    },
    bestScore: best.top1 ? best.top1.species.score : null,
    topSpecies: best.top1?.species ?? null,
    level,
  };
}

const NO_FOREST_REASON = "У цій ділянці на карті немає лісу, тож лісові гриби тут не прогнозуємо. " +
  "Видаліть ділянку й оберіть місце, де є ліс.";

/** Коротко для смужки днів. */
const LEVEL_SHORT_LABEL: Record<ProbabilityLevel, string> = {
  peak: "Пік", high: "Висока", medium: "Середня", low: "Низька", no_data: "—",
};

/** Скільки днів назад звіряти знахідки з прогнозом. */
export const FINDS_CHECK_DAYS = 60;

const dmy = (d: string) => `${d.slice(8, 10)}.${d.slice(5, 7)}.${d.slice(0, 4)}`;

function shiftDays(date: string, n: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

interface FindRow { lat: number; lng: number; species_id: string; name_ua: string | null; day: string; matched: boolean | null }

/**
 * Знахідки в ділянці (рішення PO 2026-11-15): звірка ваших тук-туків за 60 днів із прогнозом
 * того дня і ваші знахідки за ці ж тижні торік — для мінікарти. Лише власні точки.
 */
export async function areaFinds(
  deps: AnalysisDeps,
  userId: string,
  areaId: string,
  today: string,
  horizon: number,
): Promise<Record<string, unknown> | null> {
  const call = async (from: string, to: string): Promise<FindRow[]> => {
    const { data, error } = await deps.db.rpc("area_finds", { p_user_id: userId, p_area_id: areaId, p_from: from, p_to: to });
    if (error) {
      logProviderFailure("warn", "[v1-analysis] area_finds failed:", error);
      return [];
    }
    return (Array.isArray(data) ? data : []) as FindRow[];
  };
  const recent = await call(shiftDays(today, -FINDS_CHECK_DAYS), today);
  const lastYearFrom = shiftDays(today, -365 - 7);
  const lastYear = await call(lastYearFrom, shiftDays(today, -365 + horizon + 7));
  const checked = recent.filter((r) => r.matched !== null);
  const matched = checked.filter((r) => r.matched).length;
  return {
    verification: checked.length > 0 ? { matched, total: checked.length } : null,
    verification_label: checked.length > 0
      ? `Ваші знахідки тут збіглися з прогнозом: ${matched} з ${checked.length}`
      : null,
    last_year: lastYear.slice(0, 30).map((r) => ({
      lat: r.lat,
      lng: r.lng,
      mushroom_type: r.species_id,
      name: r.name_ua ?? "Гриб",
      date_label: dmy(String(r.day).slice(0, 10)),
    })),
    last_year_label: lastYear.length > 0 ? `Торік у ці тижні: ${lastYear.length} ${lastYear.length === 1 ? "знахідка" : lastYear.length < 5 ? "знахідки" : "знахідок"}` : null,
  };
}

/** «Як відрізнити» для видів, що є найкращими або альтернативою хоча б одного дня. */
export function identifyFor(views: Array<{ top1: unknown; alternative: unknown }>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const v of views) {
    for (const s of [v.top1, v.alternative] as Array<{ mushroom_type?: string } | null>) {
      const t = s?.mushroom_type;
      if (t && IDENTIFY[t] && !out[t]) out[t] = IDENTIFY[t];
    }
  }
  return out;
}

/**
 * «Інші гриби сезону»: види в сезоні без шансу в жодному з лісів ділянки — з причиною. Якщо
 * вид має шанс хоча б в одному лісі, він у кошику, а не тут.
 */
export function othersOf(runs: Array<{ forestType: string | null; result: ForecastResult }>): Array<Record<string, unknown>> {
  const withChance = new Set(runs.flatMap((r) => (r.result.candidates ?? []).map((s) => s.mushroom_type)));
  // Для кожного виду — найдоречніше пояснення серед лісів ділянки: ліс, де його дерева є
  // (тоді причина — холод, сезон, хвиля), а не «немає дерев» з першого-ліпшого лісу.
  const best = new Map<string, { s: ScoredSpecies; weather: ForecastResult["weather"]; date: string; rank: number }>();
  for (const run of runs) {
    for (const s of run.result.others ?? []) {
      if (withChance.has(s.mushroom_type)) continue;
      const forestMiss = s.missed.some((r) => r.startsWith("forest mismatch"));
      const rank = forestMiss ? 0 : 1;
      const prev = best.get(s.mushroom_type);
      if (!prev || rank > prev.rank) best.set(s.mushroom_type, { s, weather: run.result.weather, date: run.result.date, rank });
    }
  }
  const out: Array<Record<string, unknown>> = [];
  for (const { s, weather, date, rank } of best.values()) {
    const season = seasonReason(s.missed, date);
    if (season) {
      // Сезон минув / ще не почався — лише для грибів, чиї дерева є в ділянці.
      if (rank === 0) continue;
      out.push({ mushroom_type: s.mushroom_type, name_ua: s.name_ua, reason_label: season, group: "season" });
    } else {
      out.push({ mushroom_type: s.mushroom_type, name_ua: s.name_ua, reason_label: otherReasonLabel(s.missed, weather), group: "today" });
    }
  }
  const order = (g: unknown) => (g === "today" ? 0 : 1);
  return out.sort((a, b) => order(a.group) - order(b.group) || String(a.name_ua).localeCompare(String(b.name_ua), "uk"));
}

const dm2 = (mmdd: string) => `${mmdd.slice(3, 5)}.${mmdd.slice(0, 2)}`;
const dayOfYear = (mmdd: string) => {
  const d = new Date(`2001-${mmdd}T00:00:00Z`);
  return Math.round((d.getTime() - Date.UTC(2001, 0, 1)) / 86_400_000);
};

/**
 * Поза сезоном: «Сезон 01.07–31.10 уже минув» або «Сезон з 15.04 — ще не почався» (що ближче
 * за календарем). Не поза сезоном — null.
 */
export function seasonReason(missed: string[], date: string): string | null {
  const today = date.slice(5, 10);
  for (const r of missed) {
    const m = r.match(/outside season \[(\d\d-\d\d)\.\.(\d\d-\d\d)\]/);
    if (m) {
      const [start, end] = [m[1], m[2]];
      const t = dayOfYear(today);
      const sinceEnd = (t - dayOfYear(end) + 365) % 365;
      const untilStart = (dayOfYear(start) - t + 365) % 365;
      return sinceEnd <= untilStart
        ? `Сезон ${dm2(start)}–${dm2(end)} уже минув`
        : `Сезон з ${dm2(start)} — ще не почався`;
    }
    if (/^wave ".*" not allowed/.test(r)) return "Зараз не його хвиля — сезон ще не настав або минув";
  }
  return null;
}

/**
 * Кошик мінікарти: усі види зі шансом за день (найкращий рівень серед типів лісу ділянки),
 * від кращого — до MAX_BASKET. Лише рівні й підписи, без чисел.
 */
export function basketOf(runs: Array<{ forestType: string | null; result: ForecastResult }>): Array<Record<string, unknown>> {
  const best = new Map<string, { s: ScoredSpecies; weather: ForecastResult["weather"] }>();
  for (const run of runs) {
    for (const s of run.result.candidates ?? []) {
      if (s.probability === "no_data") continue;
      const prev = best.get(s.mushroom_type);
      if (!prev || s.score > prev.s.score) best.set(s.mushroom_type, { s, weather: run.result.weather });
    }
  }
  return [...best.values()]
    .sort((a, b) => b.s.score - a.s.score)
    .slice(0, MAX_BASKET)
    .map(({ s, weather }) => {
      const shaped = shapeSpecies(s, weather)!;
      return {
        mushroom_type: shaped.mushroom_type,
        name_ua: shaped.name_ua,
        level: shaped.level,
        level_label: shaped.level_label,
        level_color: shaped.level_color,
        when_label: shaped.when_label,
      };
    });
}

/** Анімація тижня (▶): Pro або рівень «Слідопит»; інакше — пояснення при натисканні. */
export function weekAnimation(pro: boolean, rating: number): Record<string, unknown> {
  const allowed = pro || rating >= TRACKER_RATING;
  return { allowed, locked_label: allowed ? null : WEEK_ANIMATION_LOCKED_LABEL };
}

/** Рейтинг користувача (для рівня «Слідопит»); немає даних — 0. */
async function loadRating(db: AnalysisDb, userId: string): Promise<number> {
  try {
    const { data, error } = await db.from("users").select("rating").eq("id", userId).maybeSingle();
    if (error || !data) return 0;
    const r = Number((data as { rating?: unknown }).rating);
    return Number.isFinite(r) ? r : 0;
  } catch {
    return 0;
  }
}

/** Діапазон ансамблю одним рядком. */
export function rangeLabel(r: DayRange): string {
  const rain = r.rainMax < 1 ? "без опадів" : r.rainMin === r.rainMax ? `опади ${r.rainMax} мм` : `опади ${r.rainMin}–${r.rainMax} мм`;
  return `Різні моделі: ${rain}, ${r.tMin}…${r.tMax}°`;
}

/** Іконка смужки днів — узгоджена зі сценою погоди. */
function sceneIcon(scene: string): string {
  if (scene === "rain" || scene === "heavy_rain") return "rain";
  if (scene === "snow") return "snow";
  if (scene === "fog") return "fog";
  if (scene === "sunny" || scene === "heat") return "sun";
  return "cloud";
}
const dayRainLabel = (rain: number) => (rain >= 0.5 ? `опади ${Math.max(1, Math.round(rain))} мм` : "без опадів");

/** Найкращий день горизонту: найвищий рівень (від середнього), за рівності — раніший. */
export function bestDay(days: AnalyzedDay[], today: string): Record<string, unknown> | null {
  const RANK: Record<ProbabilityLevel, number> = { peak: 4, high: 3, medium: 2, low: 1, no_data: 0 };
  let best: AnalyzedDay | null = null;
  for (const d of days) {
    if (d.bestScore === null || RANK[d.level] < RANK.medium) continue;
    if (!best || RANK[d.level] > RANK[best.level] || (RANK[d.level] === RANK[best.level] && d.bestScore > best.bestScore! + 0.05)) {
      best = d;
    }
  }
  if (!best || days.length < 2) return null;
  return { date: best.view.date, label: `Найкращий день: ${dayName(best.view.date, today)}` };
}

// ─── PUT: уточнити ліс ділянки вручну (ADR-015 §15.6) ─────────────────────

async function editForest(
  req: Request,
  user: AuthUser,
  deps: AnalysisDeps,
  areaId: string,
  now: Date,
): Promise<Response> {
  if (!UUID_RE.test(areaId)) throw new HttpError(404, "not_found", "Ділянку не знайдено");
  const body = await readJson(req);
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw validationError("Тіло запиту має бути JSON-об'єктом");
  }
  const obj = body as Record<string, unknown>;
  if (!("override" in obj)) throw validationError("override — уточнення лісу або null (скинути до карти)");
  const override = validateForestOverride(obj.override);
  const { date } = validateAnalysisBody({ area_id: areaId, date: obj.date }, now);

  requireHomeRegion(await loadHomeRegionId(deps.db, user.id));
  const pro = await hasPro(deps, user);
  assertInHorizon(date, kyivToday(now), pro);
  const areas = await loadAreas(deps.db, user.id);
  const row = areas.find((a) => a.id === areaId);
  const point = row ? areaCenter(row) : null;
  if (!row || !point) throw new HttpError(404, "not_found", "Ділянку не знайдено. Можливо, її видалено.");
  if (!pro && (row.size_km === PRO_SIZE_KM || row.slot > FREE_MAX_AREAS)) {
    throw new HttpError(403, "pro_required", "Ця ділянка доступна в Pro. Безкоштовно — одна ділянка 5×5 км.");
  }
  const regionId = await pointRegion(deps.db, user.id, point.lat, point.lng);
  const area: AreaRef = { id: row.id, slot: row.slot, lat: point.lat, lng: point.lng, sizeKm: row.size_km };
  validateForestHint(obj.forest, area.sizeKm); // до списання уточнення

  // Не частіше 2 разів на добу на ділянку; переаналіз ліміт аналізів не списує.
  const edits = await deps.db.rpc("consume_forest_edit", {
    p_user_id: user.id,
    p_area_id: area.id,
    p_limit: FOREST_EDITS_PER_DAY,
  });
  if (edits.error) dbFail("consume_forest_edit", edits.error);
  if (typeof edits.data !== "number") {
    throw new HttpError(
      429,
      "forest_edit_limit_reached",
      "Сьогодні ліс цієї ділянки вже уточнено двічі. Знову можна завтра (о 00:00 за київським часом).",
      { "Retry-After": String(secondsToKyivMidnight(now)) },
    );
  }

  try {
    const limit = pro ? PRO_DAILY_LIMIT : FREE_DAILY_LIMIT;
    const usage = usageBlock(await usedToday(deps.db, user.id, area.slot), limit);
    const rating = await loadRating(deps.db, user.id);
    const data = await analyzeArea(deps, area, regionId, { date, now, pro, rating, userId: user.id }, obj.forest, override, usage);
    const saved = await deps.db.rpc("save_forest_override_guarded", {
      p_user_id: user.id,
      p_area_id: area.id,
      p_override: override ? overrideToJson(override) : null,
      p_result: data,
    });
    if (saved.error) { if ((saved.error as {message?: string}).message === "pro_required") throw new HttpError(403,"pro_required","Ділянка більше не доступна для аналізу"); dbFail("save_forest_override_guarded",saved.error); }
    if (saved.data !== true) throw new HttpError(404, "not_found", "Ділянку не знайдено. Можливо, її видалено.");
    return ok({ ...data, forest_edit: forestEditBlock(edits.data) }, req);
  } catch (err) {
    // Уточнення не збереглося — списане повертаємо.
    try {
      const r = await deps.db.rpc("refund_forest_edit", { p_user_id: user.id, p_area_id: area.id });
      if (r.error) logProviderFailure("warn", "[v1-analysis] refund_forest_edit failed:", r.error);
    } catch (refundErr) {
      logProviderFailure("warn", "[v1-analysis] refund_forest_edit failed:", refundErr);
    }
    if (err instanceof HttpError) throw err;
    logProviderFailure("error", "[v1-analysis] forest edit failed:", err);
    throw new HttpError(500, "internal_error", "Не вдалося уточнити ліс. Спробуйте ще раз.");
  }
}

/** Чи лежить точка в квадраті ділянки (центр, сторона в км). */
export function areaContains(center: { lat: number; lng: number }, sizeKm: number, lat: number, lng: number): boolean {
  const half = (sizeKm * 1000) / 2;
  const dLat = Math.abs(lat - center.lat) * 111_320;
  const dLng = Math.abs(lng - center.lng) * 111_320 * Math.cos((center.lat * Math.PI) / 180);
  return dLat <= half && dLng <= half;
}

/**
 * Доступ до прогнозу для точки (v1-forecast) — ті самі правила, що й в аналізу ділянки: своя область, дні
 * Free / Pro, точка лише всередині своєї ділянки, добовий ліміт її слоту. Прогноз не вдався — `refund`, вдався — `finish`.
 */
export async function takePointForecast(
  deps: Pick<AnalysisDeps, "db" | "hasAnalysisPro">,
  user: AuthUser,
  point: { lat: number; lng: number; date: string },
  now: Date,
): Promise<{ regionId: number; refund: () => Promise<void>; finish: () => Promise<void> }> {
  const d = deps as AnalysisDeps;
  const today = kyivToday(now);
  if (point.date < today) throw validationError("Дата прогнозу не може бути в минулому");
  requireHomeRegion(await loadHomeRegionId(d.db, user.id));
  const pro = await hasPro(d, user);
  assertInHorizon(point.date, today, pro);
  const regionId = await pointRegion(d.db, user.id, point.lat, point.lng);
  const mine = (await loadAreas(d.db, user.id)).filter((a) => {
    const c = areaCenter(a);
    return c !== null && (a.region_id === undefined || a.region_id === regionId) && areaContains(c, a.size_km, point.lat, point.lng);
  });
  if (mine.length === 0) {
    throw new HttpError(409, "area_required", "Прогноз доступний у межах вашої ділянки. Оберіть її на вкладці «Прогноз».");
  }
  const area = mine.find((a) => pro || (a.size_km !== PRO_SIZE_KM && a.slot <= FREE_MAX_AREAS));
  if (!area) throw new HttpError(403, "pro_required", "Ця ділянка доступна в Pro. Безкоштовно — одна ділянка 5×5 км.");
  const op = await beginAnalysis(d, user.id, area, pro ? PRO_DAILY_LIMIT : FREE_DAILY_LIMIT, now);
  return {
    regionId,
    refund: async () => void await cancelOperation(d, user.id, op.id),
    // Прогноз віддаємо лише тоді, коли в базі записано «готово»: інакше незакрите списання згодом повернулося б за вже
    // показаний прогноз. Відповідь могла й загубитись, тож питаємо ще раз: повтор нічого не змінює.
    finish: async () => {
      for (let i = 0; i < 2; i++) {
        try {
          const r = await d.db.rpc("analysis_finish", { p_op: op.id, p_user_id: user.id, p_result: null });
          if (!r.error) return;
          logProviderFailure("warn", "[v1-forecast] finish failed:", r.error);
        } catch (err) {
          logProviderFailure("warn", "[v1-forecast] finish failed:", err);
        }
      }
      if (await cancelOperation(d, user.id, op.id) === "done") return;
      throw new HttpError(500, "internal_error", "Не вдалося порахувати прогноз. Спробуйте пізніше.");
    },
  };
}

/**
 * Один аналіз — одна операція в базі: списано, збережено або повернуто рівно один раз. Її номер обирає сервер, тож
 * повтор після втраченої відповіді нічого не списує й не повертає вдруге. Обірване разом із процесом база повертає сама.
 */
interface Operation {
  id: string;
  slot: number;
  /** Скільки вже використано; `null` — безкоштовне оновлення. */
  used: number | null;
}

type OperationRow = { id?: string; slot?: number; used?: number | null; day?: string } | null | undefined;

/** Починає операцію; `null` — база нічого не почала (ліміт або немає слоту). Невідомо, чи почала, — скасовуємо. */
async function startOperation(
  deps: AnalysisDeps,
  userId: string,
  fn: "analysis_begin" | "analysis_begin_new",
  args: Record<string, unknown>,
): Promise<{ op: string; row: OperationRow; error: unknown }> {
  const op = crypto.randomUUID();
  let r: { data: unknown; error: unknown };
  try {
    r = await deps.db.rpc(fn, { p_op: op, p_user_id: userId, ...args });
  } catch (err) {
    r = { data: null, error: err };
  }
  // P0001 — відмова самої бази (ліміт, область): нічого не записано. Решта — невідомо.
  if (r.error && (r.error as { code?: string }).code !== "P0001") await cancelOperation(deps, userId, op);
  return { op, row: (Array.isArray(r.data) ? r.data[0] : r.data) as OperationRow, error: r.error };
}

/** `done` — результат уже збережено, хоч відповідь і загубилась. */
async function cancelOperation(deps: AnalysisDeps, userId: string, op: string): Promise<"done" | "refunded" | "unknown"> {
  try {
    const r = await deps.db.rpc("analysis_cancel", { p_op: op, p_user_id: userId });
    if (!r.error) return r.data === "done" ? "done" : "refunded";
    logProviderFailure("error", "[v1-analysis] cancel failed:", r.error);
  } catch (err) {
    logProviderFailure("error", "[v1-analysis] cancel failed:", err);
  }
  return "unknown";
}

/** Аналіз наявної ділянки; [limit] `null` — безкоштовно. `429 analysis_limit_reached`, якщо добовий ліміт вичерпано. */
async function beginAnalysis(
  deps: AnalysisDeps,
  userId: string,
  area: { id: string; slot: number },
  limit: number | null,
  now: Date,
): Promise<Operation> {
  const { op, row, error } = await startOperation(deps, userId, "analysis_begin", { p_area_id: area.id, p_slot: area.slot, p_limit: limit });
  if ((error as { message?: string } | null)?.message === "area_not_found") throw new HttpError(404, "not_found", "Ділянку не знайдено. Можливо, її видалено.");
  if (error) dbFail("analysis_begin", error);
  if (!row || (limit !== null && typeof row.used !== "number")) throw analysisLimitReached(limit ?? 0, now);
  return { id: op, slot: area.slot, used: limit === null ? null : row.used as number };
}

const analysisLimitReached = (limit: number, now: Date) =>
  new HttpError(
    429,
    "analysis_limit_reached",
    `Сьогодні використано всі ${limit} аналізів цієї ділянки. Ліміт оновиться о 00:00 за київським часом.`,
    { "Retry-After": String(secondsToKyivMidnight(now)) },
  );

/** `/v1-analysis/areas/{id}/forest` → id ділянки. */
function forestAreaIdFromPath(url: URL): string | null {
  const m = url.pathname.match(/\/v1-analysis\/areas\/([^/]+)\/forest\/?$/);
  return m ? decodeURIComponent(m[1]).toLowerCase() : null;
}

/** `/v1-analysis/areas/{id}` → id ділянки. */
function areaIdFromPath(url: URL): string | null {
  const m = url.pathname.match(/\/v1-analysis\/areas\/([^/]+)\/?$/);
  return m ? decodeURIComponent(m[1]).toLowerCase() : null;
}

/** Only rank using server-computed forecast levels and scores; the score never crosses the API. */
export function compareRanking(rows: Array<{ area_id: string; title: string; level: ProbabilityLevel; score: number | null; species_label: string | null }>) {
  const levels: Record<ProbabilityLevel, number> = { peak: 4, high: 3, medium: 2, low: 1, no_data: 0 };
  const sorted = [...rows].sort((a,b) => levels[b.level]-levels[a.level] || (b.score ?? -1)-(a.score ?? -1) || a.area_id.localeCompare(b.area_id));
  const best = sorted[0];
  const ambiguous = sorted.length > 1 && best.level === sorted[1].level && Math.abs((best.score ?? -1)-(sorted[1].score ?? -1)) <= 0.05;
  const summary = levels[best.level] < 2
    ? "Немає достатньо сприятливого прогнозу для рекомендації."
    : ambiguous ? "Найкращі ділянки мають схожий прогноз."
    : `${best.title} має найсприятливіший прогноз на обрану дату: ${LEVEL_LABEL[best.level]}.`;
  return { summary_label: summary, ranking: sorted.map(({score: _score, ...entry}, i) => ({
    ...entry, rank: i+1, level_label: LEVEL_LABEL[entry.level],
  })) };
}

function compareError(error: unknown, now: Date): never {
  switch ((error as {message?:string})?.message) {
    case "pro_required": throw new HttpError(403,"pro_required","Порівняння ділянок доступне в Pro.");
    case "not_found": throw new HttpError(404,"not_found","Ділянку не знайдено або вона недоступна.");
    case "validation_error": throw validationError("Невірні ділянки, дата або повтор запиту.");
    case "compare_in_progress": throw new HttpError(409,"compare_in_progress","Порівняння ще триває. Спробуйте повторити.", {"Retry-After":"5"});
    case "analysis_limit_reached": throw new HttpError(429,"analysis_limit_reached","Вичерпано ліміт однієї з ділянок. Жоден аналіз не списано.", {"Retry-After":String(secondsToKyivMidnight(now))});
    default: dbFail("area compare",error);
  }
}

async function readCompareBody(req: Request): Promise<unknown> {
  const max=16*1024;
  const reader=req.body?.getReader();
  if (!reader) throw validationError("Очікується JSON-об'єкт");
  const decoder=new TextDecoder("utf-8",{fatal:true});
  let total=0,raw="";
  try {
    while (true) {
      const {done,value}=await reader.read();
      if (done) break;
      total+=value.byteLength;
      if (total>max) { await reader.cancel(); throw validationError("Завеликий запит порівняння"); }
      raw+=decoder.decode(value,{stream:true});
    }
    return JSON.parse(raw+decoder.decode());
  } catch (err) {
    if (err instanceof HttpError) throw err;
    throw new HttpError(400,"invalid_json","Тіло запиту має бути JSON");
  } finally { reader.releaseLock(); }
}

async function compareAreas(req: Request, user: AuthUser, deps: AnalysisDeps, now: Date): Promise<Response> {
  assertMethod(req, ["POST"]);
  if (user.isAnonymous || !deps.hasCompareAreas || !await deps.hasCompareAreas(user.id))
    throw new HttpError(403,"pro_required","Порівняння ділянок доступне в Pro.");
  const raw = await readCompareBody(req);
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw validationError("Очікується JSON-об'єкт");
  const body = raw as Record<string,unknown>;
  if (!Array.isArray(body.area_ids) || body.area_ids.length < 2 || body.area_ids.length > 3 ||
    !body.area_ids.every((x: unknown) => typeof x === "string" && UUID_RE.test(x))) throw validationError("Оберіть 2 або 3 ділянки");
  const ids = (body.area_ids as string[]).map(x => x.toLowerCase());
  if (new Set(ids).size !== ids.length) throw validationError("Ділянки мають бути різними");
  if (typeof body.date !== "string") throw validationError("Оберіть дату прогнозу");
  const {date} = validateAnalysisBody({ area_id: ids[0], date: body.date },now);
  if (new Date(date+"T00:00:00Z").toISOString().slice(0,10) !== date) throw validationError("Невірна дата");
  assertInHorizon(date,kyivToday(now),true);
  const hints = body.forests ?? {};
  if (typeof hints !== "object" || hints === null || Array.isArray(hints) ||
    Object.keys(hints).some(id=>!ids.includes(id))) throw validationError("Невірні підказки лісу");
  const requestId = body.request_id ?? crypto.randomUUID();
  if (typeof requestId !== "string" || !UUID_RE.test(requestId)) throw validationError("Невірний request_id");
  const args = {p_user_id:user.id,p_request_id:requestId};
  const reserved = await deps.db.rpc("reserve_area_compare",{...args,p_area_ids:ids,p_date:date});
  if (reserved.error) compareError(reserved.error,now);
  const reservation = reserved.data as {lease?:string; result?:Record<string,unknown>} | null;
  if (reservation?.result) return ok(reservation.result,req);
  if (!reservation?.lease) dbFail("reserve_area_compare","missing lease");
  const lease = {...args,p_lease:reservation.lease};
  try {
    const areas = await loadAreas(deps.db,user.id);
    const rows: Parameters<typeof compareRanking>[0] = [];
    const selectedAreas = [];
    for (const id of ids) {
      const row = areas.find(a=>a.id===id);
      const point = row ? areaCenter(row) : null;
      if (!row || !point) throw new HttpError(404,"not_found","Ділянку не знайдено.");
      const regionId = await pointRegion(deps.db,user.id,point.lat,point.lng);
      validateForestHint((hints as Record<string,unknown>)[id],row.size_km);
      selectedAreas.push({id,row,point,regionId});
    }
    for (const {id,row,point,regionId} of selectedAreas) {
      const selectedDays: AnalyzedDay[] = [];
      // Reuse the same forecast calculation, not the cached client ranking. No mutation
      // of individual last results, forest edits or history during the comparison.
      await analyzeArea(deps,{id:row.id,slot:row.slot,lat:point.lat,lng:point.lng,sizeKm:row.size_km,terrain:row.terrain},
        regionId,{date,now,pro:true},(hints as Record<string,unknown>)[id],parseStoredOverride(row.forest_override),{},d=>{selectedDays.push(d);});
      const selected = selectedDays[0];
      if (!selected) throw new Error("missing comparison result");
      rows.push({area_id:id,title:areaTitle(row.slot,row.label),level:selected.level,score:selected.bestScore,
        species_label:selected.topSpecies?.name_ua ?? null});
    }
    const result = {date,...compareRanking(rows)};
    const finished = await deps.db.rpc("finish_area_compare",{...lease,p_result:result});
    if (finished.error) compareError(finished.error,now);
    if (!finished.data) dbFail("finish_area_compare","missing result");
    return ok(finished.data,req);
  } catch (err) {
    // An ambiguous commit is safe: abort only removes a still-pending matching lease.
    try {
      const cancelled=await deps.db.rpc("abort_area_compare",lease);
      if (cancelled.error) console.warn("[v1-analysis] comparison refund pending");
    } catch { console.warn("[v1-analysis] comparison refund pending"); }
    if (err instanceof HttpError) throw err;
    throw new HttpError(500,"internal_error","Не вдалося порівняти ділянки. Спробуйте ще раз.");
  }
}

async function extendedWeather(req:Request,user:AuthUser,deps:AnalysisDeps,areaId:string,now:Date):Promise<Response> {
  assertMethod(req,["GET"]);
  if (user.isAnonymous||!deps.hasWeatherMaps||!await deps.hasWeatherMaps(user.id))
    throw new HttpError(403,"pro_required","Розширена погода й карти доступні в Pro.");
  if (!UUID_RE.test(areaId)) throw new HttpError(404,"not_found","Ділянку не знайдено.");
  const row=(await loadAreas(deps.db,user.id)).find(a=>a.id===areaId);
  const point=row?areaCenter(row):null;
  if (!row||!point) throw new HttpError(404,"not_found","Ділянку не знайдено.");
  await pointRegion(deps.db,user.id,point.lat,point.lng);
  const forest=await deps.db.rpc("get_analysis_forest_grid",{p_user_id:user.id,p_area_id:areaId});
  if (forest.error) {
    if ((forest.error as {message?:string}).message==="pro_required") throw new HttpError(403,"pro_required","Ділянка більше не доступна.");
    dbFail("get_analysis_forest_grid",forest.error);
  }
  const f=forest.data as {bbox:Bbox;forest:ForestCell[]}|null;
  if (!f||!deps.gridWeather) throw new HttpError(503,"weather_unavailable","Розширені дані зараз недоступні.");
  const grid=await deps.gridWeather(point.lat,point.lng,row.size_km,f.bbox,now,false);
  if (!grid.grid) throw new HttpError(409,"weather_grid_not_ready","Оновіть аналіз ділянки, щоб завантажити розширені дані.");
  // Recheck access after cache/forest work, including an expiry or deleted area.
  if (!await deps.hasWeatherMaps(user.id)) throw new HttpError(403,"pro_required","Розширена погода й карти доступні в Pro.");
  const guard=await deps.db.rpc("assert_weather_map_access",{p_user_id:user.id,p_area_id:areaId});
  if (guard.error) {
    if ((guard.error as {message?:string}).message==="pro_required") throw new HttpError(403,"pro_required","Ділянка більше не доступна.");
    dbFail("assert_weather_map_access",guard.error);
  }
  return ok(shapeExtendedWeather(grid.grid,gridCells(f.bbox,row.size_km),f.forest),req,200,{"Cache-Control":"no-store"});
}

export async function handleAnalysis(req: Request, deps: AnalysisDeps): Promise<Response> {
  assertMethod(req, ["GET", "POST", "PUT", "DELETE"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-analysis");
  const now = deps.now ? deps.now() : new Date();

  const weatherPath=new URL(req.url).pathname.match(/\/v1-analysis\/areas\/([^/]+)\/extended-weather\/?$/);
  if (weatherPath) return await extendedWeather(req,user,deps,weatherPath[1].toLowerCase(),now);
  if (/\/v1-analysis\/compare\/?$/.test(new URL(req.url).pathname)) return await compareAreas(req,user,deps,now);

  // «Знайшли?» після походу (B3.11) — GET / POST v1-analysis/feedback
  if (isFeedbackPath(new URL(req.url))) return await handleTripFeedback(req, user, deps.db, now);

  if (req.method === "PUT") {
    const url = new URL(req.url);
    if (/\/v1-analysis\/push\/?$/.test(url.pathname)) return await registerPush(req, user, deps);
    const forestId = forestAreaIdFromPath(url);
    if (forestId) return await editForest(req, user, deps, forestId, now);
    const areaId = areaIdFromPath(url);
    if (areaId) return await renameArea(req, user, deps, areaId);
    throw new HttpError(404, "not_found", "Очікується /v1-analysis/areas/{id} або /v1-analysis/areas/{id}/forest");
  }
  if (req.method === "DELETE") {
    const id = areaIdFromPath(new URL(req.url));
    if (!id) throw new HttpError(404, "not_found", "Очікується /v1-analysis/areas/{id}");
    return await deleteArea(req, user, deps, id);
  }
  return req.method === "GET" ? await getOverview(req, user, deps) : await runAnalysis(req, user, deps, now);
}
