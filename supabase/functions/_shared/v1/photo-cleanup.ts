// ============================================================================
// B3.0b — dry-run аудиту незавершених завантажень фото.
//
// На першому, явно схваленому етапі функція ТІЛЬКИ рахує старі об'єкти без
// посилання з mushroom_picks. Шляхів у відповідь/журнал не повертає і Storage
// remove навмисно не має серед залежностей, тому видалення тут неможливе.
// ============================================================================

import { HttpError, ok, readJson } from "../http.ts";

const SERVER_KEY_HEADER = "x-mr-server-key";
const DEFAULT_GRACE_HOURS = 72;
const DEFAULT_PAGE_SIZE = 100;
const DEFAULT_MAX_SCANNED_OBJECTS = 5_000;
const MAX_ROOT_ENTRIES = 5_000;
const REFERENCE_BATCH_SIZE = 100;

const UUID =
  "[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}";
const USER_FOLDER_RE = new RegExp(`^${UUID}$`, "i");
const DRAFT_FILE_RE = new RegExp(`^${UUID}\\.(?:jpe?g|png|webp)$`, "i");

export interface StorageListEntry {
  id?: string | null;
  name: string;
  created_at?: string | null;
  updated_at?: string | null;
  metadata?: { size?: unknown } | null;
}

interface ListOptions {
  limit: number;
  offset: number;
  sortBy: { column: "name"; order: "asc" };
}

export interface PhotoCleanupSummary {
  mode: "dry_run";
  cutoff_at: string;
  scanned_objects: number;
  eligible_objects: number;
  referenced_objects: number;
  candidate_objects: number;
  candidate_bytes: number;
  deleted_objects: 0;
  truncated: boolean;
}

export interface PhotoCleanupDeps {
  serviceKeys: readonly string[];
  list(
    prefix: string,
    options: ListOptions,
  ): PromiseLike<{ data: StorageListEntry[] | null; error: unknown }>;
  findReferenced(
    paths: string[],
  ): PromiseLike<{ data: string[] | null; error: unknown }>;
  record(summary: PhotoCleanupSummary): PromiseLike<{ error: unknown }>;
  now?: () => Date;
  pageSize?: number;
  maxScannedObjects?: number;
}

interface Candidate {
  path: string;
  bytes: number;
}

function positiveInt(
  value: number | undefined,
  fallback: number,
  max: number,
): number {
  if (!Number.isSafeInteger(value) || (value ?? 0) <= 0) return fallback;
  return Math.min(value!, max);
}

function objectBytes(entry: StorageListEntry): number {
  const size = entry.metadata?.size;
  return typeof size === "number" && Number.isSafeInteger(size) && size >= 0
    ? size
    : 0;
}

function olderThan(entry: StorageListEntry, cutoffMs: number): boolean {
  // `updated_at` захищає нещодавно повторно завантажену офлайн-чернетку.
  const raw = entry.updated_at ?? entry.created_at;
  if (!raw) return false;
  const timestamp = Date.parse(raw);
  return Number.isFinite(timestamp) && timestamp < cutoffMs;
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
    throw new HttpError(
      500,
      "storage_error",
      "Не вдалося перевірити сховище фото",
    );
  }
  return data;
}

async function loadUserFolders(
  deps: PhotoCleanupDeps,
  pageSize: number,
): Promise<{
  folders: string[];
  truncated: boolean;
}> {
  const folders: string[] = [];
  for (let offset = 0; offset < MAX_ROOT_ENTRIES; offset += pageSize) {
    const page = await listPage(deps, "", pageSize, offset);
    for (const entry of page) {
      if (entry.id == null && USER_FOLDER_RE.test(entry.name)) {
        folders.push(entry.name.toLowerCase());
      }
    }
    if (page.length < pageSize) return { folders, truncated: false };
  }
  return { folders, truncated: true };
}

async function referencedPaths(
  deps: PhotoCleanupDeps,
  candidates: Candidate[],
): Promise<Set<string>> {
  const referenced = new Set<string>();
  for (
    let offset = 0;
    offset < candidates.length;
    offset += REFERENCE_BATCH_SIZE
  ) {
    const paths = candidates.slice(offset, offset + REFERENCE_BATCH_SIZE).map((
      candidate,
    ) => candidate.path);
    const { data, error } = await deps.findReferenced(paths);
    if (error || !data) {
      throw new HttpError(
        500,
        "db_error",
        "Не вдалося перевірити посилання на фото",
      );
    }
    for (const path of data) {
      if (paths.includes(path)) referenced.add(path);
    }
  }
  return referenced;
}

export async function handlePhotoCleanup(
  req: Request,
  deps: PhotoCleanupDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    throw new HttpError(405, "method_not_allowed", "Лише POST");
  }

  const serverKey = req.headers.get(SERVER_KEY_HEADER) ?? "";
  if (!serverKey || !deps.serviceKeys.includes(serverKey)) {
    throw new HttpError(401, "unauthorized", "Лише для розкладу");
  }

  const body = await readJson(req);
  const mode = body && typeof body === "object"
    ? (body as Record<string, unknown>).mode
    : null;
  if (mode !== "dry_run") {
    throw new HttpError(
      422,
      "dry_run_only",
      "На цьому етапі дозволено лише dry-run без видалення",
    );
  }

  const now = deps.now ? deps.now() : new Date();
  const cutoff = new Date(
    now.getTime() - DEFAULT_GRACE_HOURS * 60 * 60 * 1_000,
  );
  const cutoffMs = cutoff.getTime();
  const pageSize = positiveInt(deps.pageSize, DEFAULT_PAGE_SIZE, 1_000);
  const maxScanned = positiveInt(
    deps.maxScannedObjects,
    DEFAULT_MAX_SCANNED_OBJECTS,
    50_000,
  );
  const root = await loadUserFolders(deps, pageSize);

  let scanned = 0;
  let truncated = root.truncated;
  const eligible: Candidate[] = [];

  folderLoop:
  for (const folderName of root.folders) {
    for (let offset = 0;; offset += pageSize) {
      const page = await listPage(deps, folderName, pageSize, offset);
      for (const entry of page) {
        if (entry.id == null) continue; // B3.0 створює файли без вкладених тек.
        if (scanned >= maxScanned) {
          truncated = true;
          break folderLoop;
        }
        scanned++;
        if (!DRAFT_FILE_RE.test(entry.name) || !olderThan(entry, cutoffMs)) {
          continue;
        }
        eligible.push({
          path: `${folderName}/${entry.name}`,
          bytes: objectBytes(entry),
        });
      }
      if (page.length < pageSize) break;
      if (scanned >= maxScanned) {
        truncated = true;
        break folderLoop;
      }
    }
  }

  const referenced = await referencedPaths(deps, eligible);
  const candidates = eligible.filter((candidate) =>
    !referenced.has(candidate.path)
  );
  const summary: PhotoCleanupSummary = {
    mode: "dry_run",
    cutoff_at: cutoff.toISOString(),
    scanned_objects: scanned,
    eligible_objects: eligible.length,
    referenced_objects: referenced.size,
    candidate_objects: candidates.length,
    candidate_bytes: candidates.reduce(
      (sum, candidate) => sum + candidate.bytes,
      0,
    ),
    deleted_objects: 0,
    truncated,
  };

  const recorded = await deps.record(summary);
  if (recorded.error) {
    throw new HttpError(
      500,
      "db_error",
      "Не вдалося записати результат перевірки",
    );
  }
  console.info("[v1-photo-cleanup] dry-run summary", summary);
  return ok(summary, req);
}
