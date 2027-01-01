import { assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import {
  handlePhotoCleanup,
  type PhotoCleanupConfig,
  type PhotoCleanupDeps,
  type PickPhotoRow,
  type StorageListEntry,
} from "../../functions/_shared/v1/photo-cleanup.ts";

const URL = "http://localhost/v1-photo-cleanup";
const KEY = "server-secret";
const USER = "11111111-1111-4111-8111-111111111111";
const DELETED_USER = "22222222-2222-4222-8222-222222222222";
const NOW = new Date("2026-12-02T12:00:00.000Z");

const DRAFT_71 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg";
const DRAFT_73 = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.png";
const DRAFT_LIVE = "cccccccc-cccc-4ccc-8ccc-cccccccccccc.webp";
const DRAFT_DELETED = "dddddddd-dddd-4ddd-8ddd-dddddddddddd.jpg";
const PICK_LIVE = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee";
const PICK_29 = "ffffffff-ffff-4fff-8fff-ffffffffffff";
const PICK_31 = "12345678-1234-4234-8234-123456789012";
const PICK_ORPHAN = "87654321-4321-4321-8321-210987654321";

const hoursAgo = (hours: number) =>
  new Date(NOW.getTime() - hours * 3_600_000).toISOString();
const daysAgo = (days: number) => hoursAgo(days * 24);
const draftPath = (user: string, name: string) => `${user}/${name}`;
const pickPath = (id: string) => `picks/${id}.jpg`;

const file = (name: string, ageHours: number, size = 100): StorageListEntry => ({
  id: "",
  name,
  created_at: hoursAgo(ageHours),
  updated_at: hoursAgo(ageHours),
  size,
});

function request(key = KEY, body: unknown = {}): Request {
  return new Request(URL, {
    method: "POST",
    headers: { "content-type": "application/json", "x-mr-server-key": key },
    body: JSON.stringify(body),
  });
}

interface FixtureOptions {
  config?: Partial<PhotoCleanupConfig>;
  /** Тека → файли. Файли живих знахідок теж віддаємо: функція має захистити їх і без відсіву бази. */
  entries?: Record<string, StorageListEntry[]>;
  pickRows?: PickPhotoRow[];
  existingUsers?: string[];
  liveBeforeRemove?: string[];
  removeFailures?: string[];
  listError?: boolean;
}

function fixture(options: FixtureOptions = {}) {
  const config: PhotoCleanupConfig = {
    mode: "dry_run",
    draft_grace_hours: 72,
    deleted_pick_grace_days: 30,
    max_deletions_per_run: 500,
    ...options.config,
  };
  const files = Object.entries(options.entries ?? {})
    .flatMap(([dir, list]) => list.map((entry) => ({ ...entry, name: `${dir}/${entry.name}` })))
    .sort((a, b) => a.name < b.name ? -1 : 1)
    .map((entry, i) => ({ ...entry, id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}` }));
  const pickRows = options.pickRows ?? [];
  const existingUsers = new Set(options.existingUsers ?? [USER]);
  const liveBeforeRemove = new Set(options.liveBeforeRemove ?? []);
  const removeFailures = new Set(options.removeFailures ?? []);
  /** Рядки звіту: є від початку запуску, як `photo_cleanup_runs`. */
  const recorded: Array<Record<string, unknown>> = [];
  const state: { after: string | null; busy: boolean } = { after: null, busy: false };
  const removeCalls: string[] = [];
  const liveChecks: string[] = [];
  const listCalls: Array<string | null> = [];

  const deps: PhotoCleanupDeps = {
    serviceKeys: [KEY],
    now: () => NOW,
    loadConfig: () => Promise.resolve({ data: config, error: null }),
    begin: (mode, cutoffAt) => {
      if (state.busy) return Promise.resolve({ data: null, error: null });
      state.busy = true;
      recorded.push({ mode, cutoff_at: cutoffAt, resumed: state.after !== null, truncated: true, stopped_by: null });
      return Promise.resolve({ data: { run_id: recorded.length, after_object: state.after }, error: null });
    },
    save: (run, after, counts, stoppedBy) => {
      if (!state.busy || run !== recorded.length) return Promise.resolve({ data: false, error: null });
      Object.assign(recorded[run - 1], counts, { truncated: stoppedBy !== "end", stopped_by: stoppedBy });
      state.after = stoppedBy === "end" ? null : after;
      if (stoppedBy) state.busy = false;
      return Promise.resolve({ data: true, error: null });
    },
    list: (after, limit) => {
      listCalls.push(after);
      if (options.listError) {
        return Promise.resolve({ data: null, error: { message: "storage unavailable" } });
      }
      return Promise.resolve({ data: files.filter((entry) => entry.id > (after ?? "")).slice(0, limit), error: null });
    },
    findByPhotoPaths: (paths) =>
      Promise.resolve({
        data: pickRows.filter((row) =>
          typeof row.photo_url === "string" && paths.includes(row.photo_url)
        ),
        error: null,
      }),
    findByPickIds: (ids) =>
      Promise.resolve({
        data: pickRows.filter((row) => ids.includes(row.id)),
        error: null,
      }),
    findExistingUsers: (ids) =>
      Promise.resolve({
        data: ids.filter((id) => existingUsers.has(id)),
        error: null,
      }),
    hasLiveReference: (path) => {
      liveChecks.push(path);
      return Promise.resolve({ data: liveBeforeRemove.has(path), error: null });
    },
    remove: (paths) => {
      const path = paths[0];
      removeCalls.push(path);
      if (!removeFailures.has(path)) files.splice(files.findIndex((entry) => entry.name === path), 1);
      return Promise.resolve({
        error: removeFailures.has(path) ? { message: "remove failed" } : null,
      });
    },
  };
  return { deps, recorded, state, files, removeCalls, liveChecks, listCalls };
}

async function run(f: ReturnType<typeof fixture>, body: unknown = {}) {
  const response = await handle((req) => handlePhotoCleanup(req, f.deps))(
    request(KEY, body),
  );
  return { response, json: await response.json() };
}

Deno.test("B3.0b: чужий формат шляху не стає кандидатом", async () => {
  const f = fixture({
    config: { mode: "delete" },
    entries: {
      catalog: [file(DRAFT_73, 500)],
      [`${USER}/old`]: [file(DRAFT_73, 500)],
      [USER]: [
        file("notes.txt", 500),
        file("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpeg", 500),
      ],
      picks: [file(`${PICK_ORPHAN}.gif`, 500)],
    },
  });
  const { response, json } = await run(f);
  assertEquals(response.status, 200);
  assertEquals(json.data.candidate_objects, 0);
  assertEquals(f.removeCalls, []);
  assertEquals(json.data.scanned_objects, 5);
});

Deno.test("B3.0b: чернетка 71 год лишається, 73 год видаляється", async () => {
  const f = fixture({
    config: { mode: "delete" },
    entries: {
      [USER]: [file(DRAFT_71, 71, 71), file(DRAFT_73, 73, 73)],
    },
  });
  const { json } = await run(f);
  assertEquals(f.removeCalls, [draftPath(USER, DRAFT_73)]);
  assertEquals(json.data.candidate_drafts, 1);
  assertEquals(json.data.deleted_drafts, 1);
  assertEquals(json.data.deleted_bytes, 73);
});

Deno.test("B3.0b: чернетка, згадана живою або видаленою точкою, не видаляється", async () => {
  const live = draftPath(USER, DRAFT_LIVE);
  const deleted = draftPath(USER, DRAFT_DELETED);
  const f = fixture({
    config: { mode: "delete" },
    entries: {
      [USER]: [file(DRAFT_LIVE, 100), file(DRAFT_DELETED, 100)],
    },
    pickRows: [
      { id: PICK_LIVE, photo_url: live, deleted_at: null },
      { id: PICK_31, photo_url: deleted, deleted_at: daysAgo(31) },
    ],
  });
  const { json } = await run(f);
  assertEquals(json.data.referenced_objects, 2);
  assertEquals(json.data.candidate_objects, 0);
  assertEquals(f.removeCalls, []);
});

Deno.test("B3.0b: фото точки, видаленої 29 днів тому, лишається; 31 день — видаляється", async () => {
  const f = fixture({
    config: { mode: "delete" },
    entries: {
      picks: [file(`${PICK_29}.jpg`, 800, 29), file(`${PICK_31}.jpg`, 800, 31)],
    },
    pickRows: [
      { id: PICK_29, photo_url: pickPath(PICK_29), deleted_at: daysAgo(29) },
      { id: PICK_31, photo_url: pickPath(PICK_31), deleted_at: daysAgo(31) },
    ],
  });
  const { json } = await run(f);
  assertEquals(f.removeCalls, [pickPath(PICK_31)]);
  assertEquals(json.data.candidate_pick_photos, 1);
  assertEquals(json.data.deleted_pick_photos, 1);
});

Deno.test("B3.0b: файли без власника класифікуються як orphan", async () => {
  const orphanDraft = draftPath(DELETED_USER, DRAFT_73);
  const orphanPick = pickPath(PICK_ORPHAN);
  const f = fixture({
    config: { mode: "delete" },
    entries: {
      [DELETED_USER]: [file(DRAFT_73, 100)],
      picks: [file(`${PICK_ORPHAN}.jpg`, 100)],
    },
    existingUsers: [],
  });
  const { json } = await run(f);
  assertEquals(f.removeCalls, [orphanDraft, orphanPick]);
  assertEquals(json.data.candidate_orphans, 2);
  assertEquals(json.data.deleted_orphans, 2);
});

Deno.test("B3.0b: живе посилання, що з'явилось перед remove, зупиняє видалення", async () => {
  const path = draftPath(USER, DRAFT_73);
  const f = fixture({
    config: { mode: "delete" },
    entries: { [USER]: [file(DRAFT_73, 100)] },
    liveBeforeRemove: [path],
  });
  const { json } = await run(f);
  assertEquals(f.liveChecks, [path]);
  assertEquals(f.removeCalls, []);
  assertEquals(json.data.skipped_live_reference, 1);
  assertEquals(json.data.deleted_objects, 0);
});

Deno.test("B3.0b: max_deletions_per_run обмежує видалення і ставить truncated", async () => {
  const names = [DRAFT_73, DRAFT_LIVE, DRAFT_DELETED];
  const f = fixture({
    config: { mode: "delete", max_deletions_per_run: 2 },
    entries: { [USER]: names.map((name) => file(name, 100)) },
  });
  const { json } = await run(f);
  assertEquals(f.removeCalls.length, 2);
  assertEquals(json.data.deleted_objects, 2);
  assertEquals(json.data.truncated, true);
});

Deno.test("B3.0b: dry_run рахує види, але ніколи не викликає remove", async () => {
  const f = fixture({
    config: { mode: "dry_run" },
    entries: { [USER]: [file(DRAFT_73, 73, 73)] },
  });
  const { json } = await run(f, { mode: "delete" });
  assertEquals(json.data.mode, "dry_run");
  assertEquals(json.data.candidate_drafts, 1);
  assertEquals(json.data.deleted_objects, 0);
  assertEquals(f.liveChecks, []);
  assertEquals(f.removeCalls, []);
});

Deno.test("B3.0b: збій remove одного файлу не зупиняє наступні", async () => {
  const first = draftPath(USER, DRAFT_73);
  const second = draftPath(USER, DRAFT_LIVE);
  const f = fixture({
    config: { mode: "delete" },
    entries: { [USER]: [file(DRAFT_73, 100), file(DRAFT_LIVE, 100)] },
    removeFailures: [first],
  });
  const { json } = await run(f);
  assertEquals(f.removeCalls, [first, second]);
  assertEquals(json.data.failed_deletions, 1);
  assertEquals(json.data.deleted_objects, 1);
});

Deno.test("B3.0b: живе фото точки не видаляється", async () => {
  const path = pickPath(PICK_LIVE);
  const f = fixture({
    config: { mode: "delete" },
    entries: { picks: [file(`${PICK_LIVE}.jpg`, 800)] },
    pickRows: [{ id: PICK_LIVE, photo_url: path, deleted_at: null }],
  });
  const { json } = await run(f);
  assertEquals(json.data.candidate_objects, 0);
  assertEquals(f.removeCalls, []);
});

Deno.test("B3.0b: лише точний handler-only server key", async () => {
  for (
    const req of [
      new Request(URL, { method: "POST", body: "{}" }),
      request("wrong"),
      new Request(URL, {
        method: "POST",
        headers: { authorization: `Bearer ${KEY}` },
        body: "{}",
      }),
      new Request(URL, { method: "POST", headers: { apikey: KEY }, body: "{}" }),
    ]
  ) {
    const f = fixture();
    const response = await handle((r) => handlePhotoCleanup(r, f.deps))(req);
    assertEquals(response.status, 401);
    assertEquals(f.listCalls, []);
  }
});

Deno.test("B3.0b: збій Storage list закривається 500, а звіт чесно каже про помилку", async () => {
  const f = fixture({ listError: true });
  const { response, json } = await run(f);
  assertEquals(response.status, 500);
  assertEquals(json.error, "storage_error");
  assertEquals(f.recorded.map((r) => [r.scanned_objects, r.stopped_by, r.truncated]), [[0, "error", true]]);
});


Deno.test("cleanup: live thumbnail kept, deleted thumbnail removed after grace", async () => {
  const live = `picks/${PICK_LIVE}-thumb.jpg`;
  const deleted = `picks/${PICK_31}-thumb.jpg`;
  const f = fixture({
    config: { mode: "delete" },
    entries: { picks: [file(`${PICK_LIVE}-thumb.jpg`, 1000), file(`${PICK_31}-thumb.jpg`, 1000)] },
    pickRows: [
      { id: PICK_LIVE, photo_url: live, deleted_at: null },
      { id: PICK_31, photo_url: deleted, deleted_at: daysAgo(31) },
    ],
  });
  const { response, json } = await run(f);
  assertEquals(response.status, 200);
  assertEquals(json.data.deleted_pick_photos, 1);
  assertEquals(f.removeCalls, [deleted]);
});

Deno.test("cleanup: розклад отримує відповідь одразу, звіт — після роботи у фоні; без ключа фону немає", async () => {
  const work: Promise<void>[] = [];
  const call = (f: ReturnType<typeof fixture>, key = KEY) => {
    const req = request(key);
    req.headers.set("x-mr-background", "1");
    return handle((r) => handlePhotoCleanup(r, { ...f.deps, background: (w) => void work.push(w) }))(req);
  };
  const f = fixture({
    config: { mode: "delete" },
    entries: { [USER]: [file(DRAFT_73, 73)] },
  });
  const remove = f.deps.remove;
  let open = () => {};
  const gate = new Promise<void>((resolve) => open = resolve);
  f.deps.remove = async (paths) => {
    await gate;
    return await remove(paths);
  };
  assertEquals((await call(f, "wrong")).status, 401);
  assertEquals([work.length, f.listCalls.length], [0, 0]);
  const res = await call(f);
  assertEquals([res.status, (await res.json()).data, f.recorded.some((r) => r.stopped_by)], [202, { started: true }, false]);
  open();
  await work[0];
  assertEquals([f.removeCalls, f.recorded.map((r) => [r.deleted_objects, r.stopped_by])], [[draftPath(USER, DRAFT_73)], [[1, "end"]]]);

  // збій у фоні не стає необробленою помилкою, а звіт не видає себе за завершений
  const broken = fixture({ listError: true });
  assertEquals((await call(broken)).status, 202);
  await work[1];
  assertEquals(broken.recorded.map((r) => [r.stopped_by, r.truncated]), [["error", true]]);
});

Deno.test("cleanup: довгий запуск зупиняється сам, залишає звіт, а наступний продовжує", async () => {
  const names = [DRAFT_73, DRAFT_LIVE, DRAFT_DELETED];
  const entries = { [USER]: names.map((name) => file(name, 100)) };
  // годинник іде лише під час видалення: 2 × 50 с — третього файлу вже не чіпаємо
  const slowRemove = fixture({ config: { mode: "delete" }, entries });
  let t = 0;
  const remove = slowRemove.deps.remove;
  slowRemove.deps.remove = (paths) => {
    t += 50_000;
    return remove(paths);
  };
  slowRemove.deps.clock = () => t;
  await run(slowRemove);
  assertEquals(slowRemove.recorded.map((r) => [r.deleted_objects, r.candidate_objects, r.stopped_by]), [[2, 3, "time"]]);
  await run(slowRemove);
  assertEquals(slowRemove.recorded.map((r) => [r.deleted_objects, r.resumed, r.stopped_by])[1], [1, true, "end"]);

  // перегляд сховища довший за межу: далі не йдемо, звіт є
  const slowList = fixture({ entries });
  let time = 0;
  const list = slowList.deps.list;
  slowList.deps.list = (after, limit) => {
    time += 41_000;
    return list(after, limit);
  };
  slowList.deps.clock = () => time;
  slowList.deps.pageSize = 1;
  await run(slowList);
  assertEquals(slowList.recorded.map((r) => [r.scanned_objects, r.stopped_by, r.truncated]), [[2, "time", true]]);
});

const USERS = Array.from({ length: 30 }, (_, i) => `${String(i + 10).repeat(4)}-1111-4111-8111-111111111111`);
const many = (config: Partial<PhotoCleanupConfig> = {}) =>
  fixture({
    config,
    entries: Object.fromEntries(USERS.map((user) => [user, [file(DRAFT_73, 100), file(DRAFT_LIVE, 100)]])),
    existingUsers: USERS,
  });
/** Шляхи, стан яких запуск справді перевірив. */
function watchChecked(f: ReturnType<typeof fixture>): string[] {
  const checked: string[] = [];
  const find = f.deps.findByPhotoPaths;
  f.deps.findByPhotoPaths = (paths) => {
    checked.push(...paths);
    return find(paths);
  };
  return checked;
}

Deno.test("cleanup: кілька обмежених переглядів разом охоплюють кожен файл рівно раз, далі огляд починається знову", async () => {
  const f = many();
  const all = f.files.map((entry) => entry.name);
  const checked = watchChecked(f);
  // межа запуску — 7 файлів із 60, а сервер ще й віддає меншими сторінками
  f.deps.maxScannedObjects = 7;
  const list = f.deps.list;
  f.deps.list = (after, limit) => list(after, Math.min(limit, 3));
  for (let i = 0; i < 9; i++) {
    assertEquals((await run(f)).json.data.stopped_by, i < 8 ? "objects" : "end");
  }
  assertEquals(checked, all);
  assertEquals(f.recorded.map((r) => r.scanned_objects), [7, 7, 7, 7, 7, 7, 7, 7, 4]);
  assertEquals(f.recorded.map((r) => r.resumed), [false, ...Array(8).fill(true)]);
  assertEquals([f.removeCalls, f.state.after], [[], null]);
  await run(f);
  assertEquals([checked.slice(60), f.recorded[9].resumed], [all.slice(0, 7), false]);
});

Deno.test("cleanup: перелік шляхів вміщується в адресу запиту", async () => {
  const f = many();
  const find = f.deps.findByPhotoPaths;
  const longest: number[] = [];
  f.deps.findByPhotoPaths = (paths) => {
    longest.push(encodeURIComponent(paths.join(",")).length);
    return find(paths);
  };
  await run(f);
  assertEquals([longest.length, Math.max(...longest) < 6_000], [2, true]);
});

Deno.test("cleanup: межа видалень не лишає файлів позаду", async () => {
  const f = many({ mode: "delete", max_deletions_per_run: 25 });
  const all = f.files.map((entry) => entry.name);
  const stops = [];
  for (let i = 0; i < 3; i++) stops.push((await run(f)).json.data.stopped_by);
  assertEquals([stops, f.removeCalls, f.files.length], [["deletions", "deletions", "end"], all, 0]);
});

Deno.test("cleanup: сторінку, яку не вдалося перевірити, не видаляємо й не пропускаємо", async () => {
  for (const broken of ["findByPhotoPaths", "findExistingUsers", "list", "save"] as const) {
    const f = many({ mode: "delete" });
    const all = f.files.map((entry) => entry.name);
    f.deps.pageSize = 10;
    const original = f.deps[broken] as (...args: unknown[]) => PromiseLike<unknown>;
    let calls = 0;
    (f.deps as unknown as Record<string, unknown>)[broken] = (...args: unknown[]) =>
      ++calls === 3 ? Promise.resolve({ data: null, error: { message: "down" } }) : original(...args);
    const first = await run(f);
    assertEquals([broken, first.response.status, f.recorded[0].stopped_by], [broken, 500, "error"]);
    // у звіті рівно те, що справді видалено
    assertEquals([f.recorded[0].deleted_objects, f.removeCalls.length], broken === "save" ? [30, 30] : [20, 20]);
    await run(f);
    assertEquals([f.recorded[1].stopped_by, f.recorded[1].resumed, f.removeCalls, f.files.length], ["end", true, all, 0]);
  }
});

Deno.test("cleanup: жоден завислий крок не тримає запуск; непевне не видаляємо, звіт правдивий", async () => {
  const limits = { stepMs: 40, admitMs: 120, workMs: 200, reportMs: 400 };
  const expected: Record<string, unknown[]> = {
    // крок → код відповіді, причина зупинки, видалено, не підтверджено
    loadConfig: [500],
    begin: [500],
    list: [500, "error", 0, 0],
    findByPhotoPaths: [500, "error", 0, 0],
    findByPickIds: [500, "error", 0, 0],
    findExistingUsers: [500, "error", 0, 0],
  };
  for (const slow of ["loadConfig", "begin", "list", "findByPhotoPaths", "findByPickIds", "findExistingUsers", "hasLiveReference", "remove"] as const) {
    const f = fixture({
      config: { mode: "delete" },
      entries: { [USER]: [DRAFT_73, DRAFT_LIVE, DRAFT_DELETED].map((name) => file(name, 100)), picks: [file(`${PICK_ORPHAN}.jpg`, 100)] },
    });
    f.deps.limits = limits;
    (f.deps as unknown as Record<string, unknown>)[slow] = () => new Promise(() => {});
    const started = Date.now();
    const { response } = await run(f);
    if (Date.now() - started > limits.reportMs + 200) throw new Error(`${slow}: the run outlived its limit`);
    const row = f.recorded[0];
    if (expected[slow]) {
      assertEquals([slow, response.status, ...(row ? [row.stopped_by, row.deleted_objects, row.failed_deletions] : [])], [slow, ...expected[slow]]);
      assertEquals(f.removeCalls, []);
    } else {
      // непевні файли пораховано як непідтверджені, жоден не названо видаленим
      assertEquals([slow, response.status, row.deleted_objects, row.stopped_by], [slow, 200, 0, "time"]);
      assertEquals([Number(row.failed_deletions) > 0, f.files.length, f.removeCalls], [true, 4, []]);
    }
  }
});

Deno.test("cleanup: звіт записується з повторної спроби; без неї запуск лишається незавершеним", async () => {
  const limits = { stepMs: 30, admitMs: 100, workMs: 150, reportMs: 300 };
  for (const failures of [1, 2, 3]) {
    const f = many();
    f.deps.limits = limits;
    const save = f.deps.save;
    let left = failures;
    f.deps.save = (run, after, counts, stoppedBy) => {
      if (!stoppedBy || left-- <= 0) return save(run, after, counts, stoppedBy);
      return left % 2 ? new Promise(() => {}) : Promise.resolve({ data: null, error: { message: "down" } });
    };
    const { response } = await run(f);
    const row = f.recorded[0];
    assertEquals([response.status, row.scanned_objects, row.stopped_by, row.truncated], failures < 3 ? [200, 60, "end", false] : [500, 60, null, true]);
  }
});

Deno.test("cleanup: другий запуск поруч нічого не робить", async () => {
  const f = many({ mode: "delete" });
  f.state.busy = true;
  const { response, json } = await run(f);
  assertEquals([response.status, json.data, f.listCalls, f.removeCalls], [200, { busy: true }, [], []]);
});
