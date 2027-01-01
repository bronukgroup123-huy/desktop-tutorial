// ============================================================================
// B3.0b — контрольоване очищення `mushroom-photos`.
//
// Незворотна дія є останнім кроком ланцюжка: точний формат → вік → стан
// точки/власника → повторна перевірка живого посилання → Storage remove.
// Режим і пороги завжди читаються із серверної конфігурації; тіло HTTP-запиту
// не може увімкнути видалення. Звіти й логи містять лише агрегати.
//
// Працюємо сторінками: оглянули → видалили → зберегли місце й підсумок. Наступний запуск продовжує з цього місця, тож
// усі файли буде оглянуто, хоч би скільки їх було; після останнього огляд починається знову.
// ============================================================================

import { HttpError, ok, readJson } from "../http.ts";
import { answerFirst, type Background } from "./background.ts";
import { logProviderFailure } from "../log-safe.ts";

const SERVER_KEY_HEADER = "x-mr-server-key";
const DEFAULT_PAGE_SIZE = 500;
// Видаляємо меншими сторінками: якщо сервер обірве запуск, у звіті бракуватиме щонайбільше стількох видалень.
const DELETE_PAGE_SIZE = 100;
// Сервер обмежує і процесорний час функції, тож за один запуск — не більше стількох файлів.
const DEFAULT_MAX_SCANNED_OBJECTS = 20_000;
// Шляхи йдуть в адресі запиту: сотня шляхів не вміщується у 8 КБ, і сервер відмовляє (414).
const QUERY_BATCH_SIZE = 50;
const MAX_DELETIONS_HARD_LIMIT = 500;
/** Один крок (запит до бази чи сховища) довше не чекаємо. */
export const CLEANUP_STEP_MS = 10_000;
/**
 * Сервер обриває функцію приблизно після 150 с разом із фоновою роботою. Від початку запуску: після `admitMs` не
 * починаємо нової сторінки чи видалення, після `workMs` не чекаємо на жоден крок, решта до `reportMs` — на звіт.
 */
const LIMITS = { stepMs: CLEANUP_STEP_MS, admitMs: 80_000, workMs: 110_000, reportMs: 140_000 };

const UUID =
  "[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}";
const USER_FOLDER_RE = new RegExp(`^${UUID}$`, "i");
const DRAFT_FILE_RE = new RegExp(`^(${UUID})\\.(?:jpg|png|webp)$`, "i");
const PICK_FILE_RE = new RegExp(`^(${UUID})(?:-thumb\\.jpg|\\.(?:jpg|png|webp))$`, "i");

export type PhotoCleanupMode = "dry_run" | "delete";
export type PhotoCandidateKind = "draft" | "pick_photo" | "orphan";

export interface PhotoCleanupConfig {
  mode: PhotoCleanupMode;
  draft_grace_hours: number;
  deleted_pick_grace_days: number;
  max_deletions_per_run: number;
}

/** Файл сховища без живої знахідки (`photo_cleanup_objects`); `id` — номер у сховищі, `name` — повний шлях. */
export interface StorageListEntry {
  id: string;
  name: string;
  size?: unknown;
  created_at?: string | null;
  updated_at?: string | null;
}

export interface PickPhotoRow {
  id: string;
  photo_url: string | null;
  deleted_at: string | null;
}

/** Чому запуск закінчився; `end` — дійшов до останнього файла. */
export type CleanupStop = "end" | "objects" | "deletions" | "time" | "error";

/** Підсумок від початку запуску. */
export interface PhotoCleanupCounts {
  /** Файли без живої знахідки: файли живих знахідок відсіює база. */
  scanned_objects: number;
  eligible_objects: number;
  referenced_objects: number;
  candidate_objects: number;
  candidate_bytes: number;
  candidate_drafts: number;
  candidate_pick_photos: number;
  candidate_orphans: number;
  deleted_objects: number;
  deleted_drafts: number;
  deleted_pick_photos: number;
  deleted_orphans: number;
  deleted_bytes: number;
  skipped_live_reference: number;
  /** Не підтверджено: відмова, або відповіді не дочекались. */
  failed_deletions: number;
}

export type PhotoCleanupSummary = PhotoCleanupCounts & {
  mode: PhotoCleanupMode;
  cutoff_at: string;
  resumed: boolean;
  truncated: boolean;
  stopped_by: CleanupStop;
};

export interface PhotoCleanupDeps {
  serviceKeys: readonly string[];
  loadConfig(): PromiseLike<{ data: PhotoCleanupConfig | null; error: unknown }>;
  /** Рядок звіту й місце, з якого продовжити; `data: null` без помилки — інший запуск ще працює. */
  begin(
    mode: PhotoCleanupMode,
    cutoffAt: string,
  ): PromiseLike<{ data: { run_id: number; after_object: string | null } | null; error: unknown }>;
  /** Зберегти підсумок і місце; `false` — запуск уже не наш. */
  save(
    run: number,
    after: string | null,
    counts: PhotoCleanupCounts,
    stoppedBy: CleanupStop | null,
  ): PromiseLike<{ data: boolean | null; error: unknown }>;
  list(
    after: string | null,
    limit: number,
  ): PromiseLike<{ data: StorageListEntry[] | null; error: unknown }>;
  findByPhotoPaths(
    paths: string[],
  ): PromiseLike<{ data: PickPhotoRow[] | null; error: unknown }>;
  findByPickIds(
    ids: string[],
  ): PromiseLike<{ data: PickPhotoRow[] | null; error: unknown }>;
  findExistingUsers(
    ids: string[],
  ): PromiseLike<{ data: string[] | null; error: unknown }>;
  hasLiveReference(
    path: string,
  ): PromiseLike<{ data: boolean | null; error: unknown }>;
  remove(paths: string[]): PromiseLike<{ error: unknown }>;
  now?: () => Date;
  /** Годинник тривалості запуску (тести). */
  clock?: () => number;
  background?: Background;
  pageSize?: number;
  maxScannedObjects?: number;
  limits?: Partial<typeof LIMITS>;
}

interface ScannedObject {
  id: string;
  path: string;
  bytes: number;
  timestampMs: number;
  type: "draft" | "pick";
  ownerId?: string;
  pickId?: string;
}

interface Candidate extends ScannedObject {
  kind: PhotoCandidateKind;
}

function positiveInt(
  value: number | undefined,
  fallback: number,
  max: number,
): number {
  if (!Number.isSafeInteger(value) || (value ?? 0) <= 0) return fallback;
  return Math.min(value!, max);
}

function configInt(value: unknown, name: string, max: number): number {
  if (!Number.isSafeInteger(value) || Number(value) <= 0 || Number(value) > max) {
    throw new HttpError(500, "invalid_cleanup_config", `Некоректне поле конфігурації: ${name}`);
  }
  return Number(value);
}

async function loadConfig(deps: PhotoCleanupDeps, step: Step): Promise<PhotoCleanupConfig> {
  const { data, error } = await step(() => deps.loadConfig());
  if (error || !data || (data.mode !== "dry_run" && data.mode !== "delete")) {
    throw new HttpError(500, "invalid_cleanup_config", "Не вдалося прочитати конфігурацію очищення");
  }
  return {
    mode: data.mode,
    draft_grace_hours: configInt(data.draft_grace_hours, "draft_grace_hours", 24 * 30),
    deleted_pick_grace_days: configInt(data.deleted_pick_grace_days, "deleted_pick_grace_days", 3_650),
    max_deletions_per_run: configInt(
      data.max_deletions_per_run,
      "max_deletions_per_run",
      MAX_DELETIONS_HARD_LIMIT,
    ),
  };
}

function objectBytes(entry: StorageListEntry): number {
  const size = entry.size;
  return typeof size === "number" && Number.isSafeInteger(size) && size >= 0 ? size : 0;
}

function objectTimestamp(entry: StorageListEntry): number | null {
  // updated_at не дозволяє видалити щойно перезавантажену офлайн-чернетку.
  const raw = entry.updated_at ?? entry.created_at;
  if (!raw) return null;
  const timestamp = Date.parse(raw);
  return Number.isFinite(timestamp) ? timestamp : null;
}

type Step = <T>(work: () => PromiseLike<T>, until?: number) => Promise<T>;

/** Крок не триває довше за `stepMs` і не виходить за `until` (мс від початку запуску). */
function bounded(elapsed: () => number, limits: typeof LIMITS): Step {
  return async (work, until = limits.workMs) => {
    const left = Math.min(until - elapsed(), limits.stepMs);
    if (left <= 0) throw new DOMException("deadline", "TimeoutError");
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      return await Promise.race([
        work(),
        new Promise<never>((_, reject) => {
          timer = setTimeout(() => reject(new DOMException("deadline", "TimeoutError")), left);
        }),
      ]);
    } finally {
      clearTimeout(timer);
    }
  };
}

/** Лише `<користувач>/<чернетка>.<ext>` і `picks/<знахідка>.<ext>`; решту не чіпаємо. */
function parseObject(entry: StorageListEntry): ScannedObject | null {
  const [folder, file, ...rest] = entry.name.split("/");
  const timestampMs = objectTimestamp(entry);
  if (!file || rest.length > 0 || timestampMs === null) return null;
  const common = { id: entry.id, path: entry.name, bytes: objectBytes(entry), timestampMs };
  if (folder === "picks") {
    const match = PICK_FILE_RE.exec(file);
    return match && { ...common, type: "pick", pickId: match[1].toLowerCase() };
  }
  if (!USER_FOLDER_RE.test(folder) || !DRAFT_FILE_RE.test(file)) return null;
  return { ...common, type: "draft", ownerId: folder.toLowerCase() };
}

async function batched<T>(
  values: string[],
  step: Step,
  query: (batch: string[]) => PromiseLike<{ data: T[] | null; error: unknown }>,
  errorCode: string,
): Promise<T[]> {
  const unique = [...new Set(values)];
  const result: T[] = [];
  for (let offset = 0; offset < unique.length; offset += QUERY_BATCH_SIZE) {
    const { data, error } = await step(() => query(unique.slice(offset, offset + QUERY_BATCH_SIZE)));
    if (error || !data) {
      throw new HttpError(500, "db_error", errorCode);
    }
    result.push(...data);
  }
  return result;
}

function groupRows(rows: PickPhotoRow[], key: (row: PickPhotoRow) => string | null): Map<string, PickPhotoRow[]> {
  const grouped = new Map<string, PickPhotoRow[]>();
  for (const row of rows) {
    const value = key(row);
    if (!value) continue;
    const normalized = value.toLowerCase();
    grouped.set(normalized, [...(grouped.get(normalized) ?? []), row]);
  }
  return grouped;
}

async function classifyCandidates(
  deps: PhotoCleanupDeps,
  step: Step,
  objects: ScannedObject[],
  draftCutoffMs: number,
  deletedPickCutoffMs: number,
): Promise<{ candidates: Candidate[]; eligible: number; referenced: number }> {
  const [pathRows, idRows, existingUsers] = await Promise.all([
    batched(objects.map((object) => object.path), step, (batch) => deps.findByPhotoPaths(batch), "Не вдалося перевірити посилання на фото"),
    batched(
      objects.flatMap((object) => object.pickId ? [object.pickId] : []),
      step,
      (batch) => deps.findByPickIds(batch),
      "Не вдалося перевірити точки",
    ),
    batched(
      objects.flatMap((object) => object.ownerId ? [object.ownerId] : []),
      step,
      (batch) => deps.findExistingUsers(batch),
      "Не вдалося перевірити власників",
    ),
  ]);
  const byPath = groupRows(pathRows, (row) => row.photo_url);
  const byId = groupRows(idRows, (row) => row.id);
  const owners = new Set(existingUsers.map((id) => id.toLowerCase()));
  const candidates: Candidate[] = [];
  let eligible = 0;
  let referenced = 0;

  for (const object of objects) {
    const refs = byPath.get(object.path.toLowerCase()) ?? [];
    if (object.type === "draft") {
      if (object.timestampMs >= draftCutoffMs) continue;
      eligible++;
      // Чернетку не можна видаляти, якщо її згадує будь-яка точка, навіть soft-deleted.
      if (refs.length > 0) {
        referenced++;
        continue;
      }
      candidates.push({
        ...object,
        kind: owners.has(object.ownerId!) ? "draft" : "orphan",
      });
      continue;
    }

    const sameId = byId.get(object.pickId!) ?? [];
    if (refs.some((row) => row.deleted_at === null)) {
      eligible++;
      referenced++;
      continue;
    }
    if (refs.length > 0) {
      eligible++;
      const allOldDeleted = refs.every((row) => {
        if (!row.deleted_at) return false;
        const deletedAt = Date.parse(row.deleted_at);
        return Number.isFinite(deletedAt) && deletedAt < deletedPickCutoffMs;
      });
      if (allOldDeleted) candidates.push({ ...object, kind: "pick_photo" });
      else referenced++;
      continue;
    }
    // Якщо id точки існує з іншим шляхом — консервативно нічого не видаляємо.
    if (sameId.length > 0) {
      eligible++;
      referenced++;
      continue;
    }
    if (object.timestampMs < draftCutoffMs) {
      eligible++;
      candidates.push({ ...object, kind: "orphan" });
    }
  }
  return { candidates, eligible, referenced };
}

export async function handlePhotoCleanup(
  req: Request,
  deps: PhotoCleanupDeps,
): Promise<Response> {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "Лише POST");

  const serverKey = req.headers.get(SERVER_KEY_HEADER) ?? "";
  if (!serverKey || !deps.serviceKeys.includes(serverKey)) {
    throw new HttpError(401, "unauthorized", "Лише для розкладу");
  }

  // Тіло читаємо лише для коректної JSON-валідації. Mode звідси навмисно не беремо.
  await readJson(req);
  return answerFirst(req, deps.background, "v1-photo-cleanup", () => cleanUp(deps)) ??
    ok(await cleanUp(deps), req);
}

const noCounts = (): PhotoCleanupCounts => ({
  scanned_objects: 0,
  eligible_objects: 0,
  referenced_objects: 0,
  candidate_objects: 0,
  candidate_bytes: 0,
  candidate_drafts: 0,
  candidate_pick_photos: 0,
  candidate_orphans: 0,
  deleted_objects: 0,
  deleted_drafts: 0,
  deleted_pick_photos: 0,
  deleted_orphans: 0,
  deleted_bytes: 0,
  skipped_live_reference: 0,
  failed_deletions: 0,
});

/** Видалити один файл; усе непевне — «не підтверджено», і файл перевірить наступний огляд. */
async function removeOne(deps: PhotoCleanupDeps, step: Step, candidate: Candidate, counts: PhotoCleanupCounts) {
  try {
    // Критичний останній крок: перевірка виконується безпосередньо перед remove.
    const live = await step(() => deps.hasLiveReference(candidate.path));
    if (live.error || live.data === null) {
      counts.failed_deletions++;
      return;
    }
    if (live.data) {
      counts.skipped_live_reference++;
      return;
    }
    const removed = await step(() => deps.remove([candidate.path]));
    if (removed.error) {
      counts.failed_deletions++;
      return;
    }
  } catch (_) {
    counts.failed_deletions++;
    return;
  }
  counts.deleted_objects++;
  counts[`deleted_${candidate.kind}s`]++;
  counts.deleted_bytes += candidate.bytes;
}

async function cleanUp(deps: PhotoCleanupDeps): Promise<PhotoCleanupSummary | { busy: true }> {
  const clock = deps.clock ?? Date.now;
  const started = clock();
  const elapsed = () => clock() - started;
  const limits = { ...LIMITS, ...deps.limits };
  const step = bounded(elapsed, limits);

  const config = await loadConfig(deps, step);
  const now = deps.now ? deps.now() : new Date();
  const draftCutoff = new Date(now.getTime() - config.draft_grace_hours * 3_600_000);
  const deletedPickCutoffMs = now.getTime() - config.deleted_pick_grace_days * 86_400_000;
  const pageSize = positiveInt(deps.pageSize, config.mode === "delete" ? DELETE_PAGE_SIZE : DEFAULT_PAGE_SIZE, 1_000);
  const maxScanned = positiveInt(deps.maxScannedObjects, DEFAULT_MAX_SCANNED_OBJECTS, 50_000);

  const begun = await step(() => deps.begin(config.mode, draftCutoff.toISOString()));
  if (begun.error) throw new HttpError(500, "db_error", "Не вдалося почати очищення");
  if (!begun.data) {
    console.info("[v1-photo-cleanup] another run is still working");
    return { busy: true };
  }
  const run = begun.data.run_id;
  const resumed = begun.data.after_object !== null;
  let after = begun.data.after_object;
  const counts = noCounts();

  /** Одна сторінка; повертає причину зупинки або `null` — йти далі. */
  const page = async (): Promise<CleanupStop | null> => {
    if (elapsed() >= limits.admitMs) return "time";
    const room = maxScanned - counts.scanned_objects;
    if (room <= 0) return "objects";
    const { data, error } = await step(() => deps.list(after, Math.min(pageSize, room)));
    if (error || !data) throw new HttpError(500, "storage_error", "Не вдалося перевірити сховище фото");
    // До порожньої сторінки, а не до неповної: сервер може віддати менше рядків, ніж просили.
    if (data.length === 0) return "end";
    const objects = data.map(parseObject).filter((object) => object !== null);
    const found = await classifyCandidates(deps, step, objects, draftCutoff.getTime(), deletedPickCutoffMs);
    counts.scanned_objects += data.length;
    counts.eligible_objects += found.eligible;
    counts.referenced_objects += found.referenced;
    counts.candidate_objects += found.candidates.length;
    for (const candidate of found.candidates) {
      counts[`candidate_${candidate.kind}s`]++;
      counts.candidate_bytes += candidate.bytes;
    }
    if (config.mode === "delete") {
      for (const candidate of found.candidates) {
        if (counts.deleted_objects >= config.max_deletions_per_run) return "deletions";
        if (elapsed() >= limits.admitMs) return "time";
        await removeOne(deps, step, candidate, counts);
        after = candidate.id;
      }
    }
    after = data[data.length - 1].id;
    const saved = await step(() => deps.save(run, after, counts, null));
    if (saved.error || !saved.data) throw new HttpError(500, "db_error", "Не вдалося зберегти місце зупинки");
    return null;
  };

  let stoppedBy: CleanupStop | null = null;
  let failure: unknown;
  try {
    while (!stoppedBy) stoppedBy = await page();
  } catch (err) {
    // Сторінку, яку не вдалося перевірити, не видаляємо й не пропускаємо: наступний запуск почне з неї.
    stoppedBy = elapsed() >= limits.workMs ? "time" : "error";
    if (stoppedBy === "error") failure = err;
  }

  await finish(step, limits, () => deps.save(run, after, counts, stoppedBy));
  const summary: PhotoCleanupSummary = {
    mode: config.mode,
    cutoff_at: draftCutoff.toISOString(),
    resumed,
    ...counts,
    truncated: stoppedBy !== "end",
    stopped_by: stoppedBy,
  };
  console.info("[v1-photo-cleanup] aggregate summary", summary);
  if (failure) throw failure;
  return summary;
}

/** Закінчити звіт: до трьох спроб у залишеному на це часі. Без успіху рядок лишається незавершеним. */
async function finish(
  step: Step,
  limits: typeof LIMITS,
  save: () => ReturnType<PhotoCleanupDeps["save"]>,
) {
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const { data, error } = await step(save, limits.reportMs);
      if (data && !error) return;
      if (!error) break; // запуск уже не наш
      logProviderFailure("warn", "[v1-photo-cleanup] report not saved:", error);
    } catch (err) {
      logProviderFailure("warn", "[v1-photo-cleanup] report not saved:", err);
    }
  }
  throw new HttpError(500, "db_error", "Не вдалося записати результат очищення");
}
