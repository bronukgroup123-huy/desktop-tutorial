// ============================================================================
// B3.0b — контрольоване очищення `mushroom-photos`.
//
// Незворотна дія є останнім кроком ланцюжка: точний формат → вік → стан
// точки/власника → повторна перевірка живого посилання → Storage remove.
// Режим і пороги завжди читаються із серверної конфігурації; тіло HTTP-запиту
// не може увімкнути видалення. Звіти й логи містять лише агрегати.
// ============================================================================

import { HttpError, ok, readJson } from "../http.ts";
import { answerFirst, type Background } from "./background.ts";

const SERVER_KEY_HEADER = "x-mr-server-key";
const DEFAULT_PAGE_SIZE = 100;
const DEFAULT_MAX_SCANNED_OBJECTS = 5_000;
const MAX_ROOT_ENTRIES = 5_000;
const QUERY_BATCH_SIZE = 100;
const MAX_DELETIONS_HARD_LIMIT = 500;
// Сервер обриває функцію приблизно після 150 с разом із фоновою роботою, і тоді звіту не буде. Тож після цих меж
// зупиняємось самі: звіт із `truncated`, решта — наступного запуску.
const SCAN_FOR_MS = 60_000;
const DELETE_FOR_MS = 100_000;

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

export interface StorageListEntry {
  id?: string | null;
  name: string;
  created_at?: string | null;
  updated_at?: string | null;
  metadata?: { size?: unknown } | null;
}

export interface PickPhotoRow {
  id: string;
  photo_url: string | null;
  deleted_at: string | null;
}

interface ListOptions {
  limit: number;
  offset: number;
  sortBy: { column: "name"; order: "asc" };
}

export interface PhotoCleanupSummary {
  mode: PhotoCleanupMode;
  cutoff_at: string;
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
  failed_deletions: number;
  truncated: boolean;
}

export interface PhotoCleanupDeps {
  serviceKeys: readonly string[];
  loadConfig(): PromiseLike<{ data: PhotoCleanupConfig | null; error: unknown }>;
  list(
    prefix: string,
    options: ListOptions,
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
  record(summary: PhotoCleanupSummary): PromiseLike<{ error: unknown }>;
  now?: () => Date;
  /** Годинник тривалості запуску (тести). */
  clock?: () => number;
  background?: Background;
  pageSize?: number;
  maxScannedObjects?: number;
}

interface ScannedObject {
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

async function loadConfig(deps: PhotoCleanupDeps): Promise<PhotoCleanupConfig> {
  const { data, error } = await deps.loadConfig();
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
  const size = entry.metadata?.size;
  return typeof size === "number" && Number.isSafeInteger(size) && size >= 0 ? size : 0;
}

function objectTimestamp(entry: StorageListEntry): number | null {
  // updated_at не дозволяє видалити щойно перезавантажену офлайн-чернетку.
  const raw = entry.updated_at ?? entry.created_at;
  if (!raw) return null;
  const timestamp = Date.parse(raw);
  return Number.isFinite(timestamp) ? timestamp : null;
}

async function listPage(
  deps: PhotoCleanupDeps,
  prefix: string,
  limit: number,
  offset: number,
): Promise<StorageListEntry[]> {
  const { data, error } = await deps.list(prefix, {
    limit,
    offset,
    sortBy: { column: "name", order: "asc" },
  });
  if (error || !data) {
    throw new HttpError(500, "storage_error", "Не вдалося перевірити сховище фото");
  }
  return data;
}

async function loadKnownFolders(
  deps: PhotoCleanupDeps,
  pageSize: number,
): Promise<{ userFolders: string[]; hasPicksFolder: boolean; truncated: boolean }> {
  const users = new Set<string>();
  let hasPicksFolder = false;
  for (let offset = 0; offset < MAX_ROOT_ENTRIES; offset += pageSize) {
    const page = await listPage(deps, "", pageSize, offset);
    for (const entry of page) {
      if (entry.id != null) continue;
      if (USER_FOLDER_RE.test(entry.name)) users.add(entry.name.toLowerCase());
      else if (entry.name === "picks") hasPicksFolder = true;
    }
    if (page.length < pageSize) {
      return { userFolders: [...users].sort(), hasPicksFolder, truncated: false };
    }
  }
  return { userFolders: [...users].sort(), hasPicksFolder, truncated: true };
}

async function scanObjects(
  deps: PhotoCleanupDeps,
  pageSize: number,
  maxScanned: number,
  outOfTime: () => boolean,
): Promise<{ objects: ScannedObject[]; scanned: number; truncated: boolean }> {
  const root = await loadKnownFolders(deps, pageSize);
  const objects: ScannedObject[] = [];
  let scanned = 0;
  let truncated = root.truncated;

  const scanFolder = async (prefix: string, type: "draft" | "pick") => {
    for (let offset = 0;; offset += pageSize) {
      if (outOfTime()) {
        truncated = true;
        return false;
      }
      const page = await listPage(deps, prefix, pageSize, offset);
      for (const entry of page) {
        if (entry.id == null) continue;
        if (scanned >= maxScanned) {
          truncated = true;
          return false;
        }
        scanned++;
        const match = (type === "draft" ? DRAFT_FILE_RE : PICK_FILE_RE).exec(entry.name);
        const timestampMs = objectTimestamp(entry);
        if (!match || timestampMs === null) continue;
        objects.push({
          path: `${prefix}/${entry.name}`,
          bytes: objectBytes(entry),
          timestampMs,
          type,
          ...(type === "draft" ? { ownerId: prefix } : { pickId: match[1].toLowerCase() }),
        });
      }
      if (page.length < pageSize) return true;
      if (scanned >= maxScanned) {
        truncated = true;
        return false;
      }
    }
  };

  for (const folder of root.userFolders) {
    if (!(await scanFolder(folder, "draft"))) break;
  }
  if (!truncated && root.hasPicksFolder) await scanFolder("picks", "pick");
  return { objects, scanned, truncated };
}

async function batched<T>(
  values: string[],
  query: (batch: string[]) => PromiseLike<{ data: T[] | null; error: unknown }>,
  errorCode: string,
): Promise<T[]> {
  const unique = [...new Set(values)];
  const result: T[] = [];
  for (let offset = 0; offset < unique.length; offset += QUERY_BATCH_SIZE) {
    const { data, error } = await query(unique.slice(offset, offset + QUERY_BATCH_SIZE));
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
  objects: ScannedObject[],
  draftCutoffMs: number,
  deletedPickCutoffMs: number,
): Promise<{ candidates: Candidate[]; eligible: number; referenced: number }> {
  const [pathRows, idRows, existingUsers] = await Promise.all([
    batched(objects.map((object) => object.path), (batch) => deps.findByPhotoPaths(batch), "Не вдалося перевірити посилання на фото"),
    batched(
      objects.flatMap((object) => object.pickId ? [object.pickId] : []),
      (batch) => deps.findByPickIds(batch),
      "Не вдалося перевірити точки",
    ),
    batched(
      objects.flatMap((object) => object.ownerId ? [object.ownerId] : []),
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
  candidates.sort((a, b) => a.path.localeCompare(b.path));
  return { candidates, eligible, referenced };
}

function countKinds(candidates: Candidate[]) {
  return {
    candidate_drafts: candidates.filter((c) => c.kind === "draft").length,
    candidate_pick_photos: candidates.filter((c) => c.kind === "pick_photo").length,
    candidate_orphans: candidates.filter((c) => c.kind === "orphan").length,
  };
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

async function cleanUp(deps: PhotoCleanupDeps): Promise<PhotoCleanupSummary> {
  const clock = deps.clock ?? Date.now;
  const started = clock();
  const config = await loadConfig(deps);
  const now = deps.now ? deps.now() : new Date();
  const draftCutoff = new Date(now.getTime() - config.draft_grace_hours * 3_600_000);
  const deletedPickCutoffMs = now.getTime() - config.deleted_pick_grace_days * 86_400_000;
  const pageSize = positiveInt(deps.pageSize, DEFAULT_PAGE_SIZE, 1_000);
  const maxScanned = positiveInt(deps.maxScannedObjects, DEFAULT_MAX_SCANNED_OBJECTS, 50_000);
  const scan = await scanObjects(deps, pageSize, maxScanned, () => clock() - started >= SCAN_FOR_MS);
  const classified = await classifyCandidates(
    deps,
    scan.objects,
    draftCutoff.getTime(),
    deletedPickCutoffMs,
  );
  const kindCounts = countKinds(classified.candidates);

  let deletedDrafts = 0;
  let deletedPickPhotos = 0;
  let deletedOrphans = 0;
  let deletedBytes = 0;
  let skippedLiveReference = 0;
  let failedDeletions = 0;
  let truncated = scan.truncated;

  if (config.mode === "delete") {
    for (let index = 0; index < classified.candidates.length; index++) {
      const deleted = deletedDrafts + deletedPickPhotos + deletedOrphans;
      if (deleted >= config.max_deletions_per_run || clock() - started >= DELETE_FOR_MS) {
        truncated = true;
        break;
      }
      const candidate = classified.candidates[index];
      // Критичний останній крок: перевірка виконується безпосередньо перед remove.
      const live = await deps.hasLiveReference(candidate.path);
      if (live.error || live.data === null) {
        failedDeletions++;
        continue;
      }
      if (live.data) {
        skippedLiveReference++;
        continue;
      }
      const removed = await deps.remove([candidate.path]);
      if (removed.error) {
        failedDeletions++;
        continue;
      }
      if (candidate.kind === "draft") deletedDrafts++;
      else if (candidate.kind === "pick_photo") deletedPickPhotos++;
      else deletedOrphans++;
      deletedBytes += candidate.bytes;
    }
  }

  const deletedObjects = deletedDrafts + deletedPickPhotos + deletedOrphans;
  const summary: PhotoCleanupSummary = {
    mode: config.mode,
    cutoff_at: draftCutoff.toISOString(),
    scanned_objects: scan.scanned,
    eligible_objects: classified.eligible,
    referenced_objects: classified.referenced,
    candidate_objects: classified.candidates.length,
    candidate_bytes: classified.candidates.reduce((sum, candidate) => sum + candidate.bytes, 0),
    ...kindCounts,
    deleted_objects: deletedObjects,
    deleted_drafts: deletedDrafts,
    deleted_pick_photos: deletedPickPhotos,
    deleted_orphans: deletedOrphans,
    deleted_bytes: deletedBytes,
    skipped_live_reference: skippedLiveReference,
    failed_deletions: failedDeletions,
    truncated,
  };

  const recorded = await deps.record(summary);
  if (recorded.error) {
    throw new HttpError(500, "db_error", "Не вдалося записати результат очищення");
  }
  console.info("[v1-photo-cleanup] aggregate summary", summary);
  return summary;
}
