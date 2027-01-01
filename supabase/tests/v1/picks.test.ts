import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import { distanceM } from "../../functions/_shared/picks/fuzz.ts";
import {
  handlePicks,
  parsePicksRoute,
  pickPresentation,
  type PicksStorage,
  uploadUrlExpiresAt,
} from "../../functions/_shared/v1/picks.ts";
import { buildJpeg, buildPng, concat, jpegWithExif } from "../picks/fixtures.ts";
import { type Call, mockDb, req, type Results, RL_BLOCKED, RL_OK, verifyAs, verifyNone } from "./mock-db.ts";

const NOW = new Date("2026-11-10T12:00:00Z");
const USER = "11111111-1111-4111-8111-111111111111";
const OTHER = "22222222-2222-4222-8222-222222222222";
const CLIENT = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const PICK_ID = "99999999-9999-4999-8999-999999999999";
const KYIV = { lat: 50.4501, lng: 30.5234 };
const DRAFT = `${USER}/${CLIENT}.jpg`;
const FINAL = `picks/${PICK_ID}-thumb.jpg`;
const SECRET = "test-fuzz-secret";
const UPLOAD = "http://localhost/v1-picks/upload-url";
const CREATE = "http://localhost/v1-picks";

const enc = new TextEncoder();
const includesAscii = (bytes: Uint8Array, text: string) => new TextDecoder("latin1").decode(bytes).includes(text);

// ─── Моки ───────────────────────────────────────────────────────────────────

function mockStorage(
  files: Record<string, Uint8Array> = {},
  fail: { download?: unknown; upload?: unknown; remove?: unknown } = {},
) {
  const store = new Map(Object.entries(files));
  const calls: Array<{ op: string; path: string; options?: unknown }> = [];
  let tokens = 0;
  const storage: PicksStorage = {
    createSignedUploadUrl(path, options) {
      calls.push({ op: "sign", path, options });
      const token = `token-${++tokens}`;
      return Promise.resolve({
        data: {
          signedUrl: `https://proj.supabase.co/storage/v1/object/upload/sign/mushroom-photos/${path}?token=${token}`,
          token,
          path,
        },
        error: null,
      });
    },
    download(path) {
      calls.push({ op: "download", path });
      if (fail.download) return Promise.resolve({ data: null, error: fail.download });
      const file = store.get(path);
      return Promise.resolve(
        file
          ? { data: new Blob([file as BlobPart]), error: null }
          : { data: null, error: { status: 400, message: "Object not found" } },
      );
    },
    upload(path, body, options) {
      calls.push({ op: "upload", path, options });
      if (fail.upload) return Promise.resolve({ data: null, error: fail.upload });
      store.set(path, body);
      return Promise.resolve({ data: { path }, error: null });
    },
    remove(paths) {
      for (const path of paths) {
        calls.push({ op: "remove", path });
      }
      if (fail.remove) return Promise.resolve({ data: null, error: fail.remove });
      for (const path of paths) store.delete(path);
      return Promise.resolve({ data: [], error: null });
    },
    createSignedUrl(path, expiresIn) {
      calls.push({ op: "sign-read", path, options: expiresIn });
      return Promise.resolve({ data: { signedUrl: `https://proj.supabase.co/signed/${path}?t=1` }, error: null });
    },
  };
  return { storage, store, calls };
}

const created = (visibility: string) => ({
  data: {
    allowed: true,
    created: true,
    pick: { id: PICK_ID, pick_type: visibility, verification_status: "pending" },
  },
  error: null,
});

/** БД «усе добре»: область обрана, точка в області, вид є, ліміт дозволяє. */
function db(extra: Results = {}) {
  return mockDb({
    ...RL_OK,
    "users.select": { data: { home_region_id: 10 }, error: null },
    "mushroom_picks.select": { data: null, error: null },
    "mushroom_catalog.select": { data: { id: "boletus_edulis" }, error: null },
    "rpc.point_in_region": { data: true, error: null },
    "rpc.can_create_pick": { data: [{ allowed: true, code: null, message: null }], error: null },
    "rpc.take_pick_upload": { data: true, error: null },
    "rpc.pick_neighbour_displays": { data: [], error: null },
    "rpc.create_pick_guarded": (call: Call) => created(String((call.args[0] as Record<string, unknown>).p_visibility)),
    ...extra,
  });
}

/** Телефон перевірив фото: на ньому гриб, вид той самий. */
const AI_OK = {
  model_version: "test",
  subject: "mushroom",
  top: [{ species_id: "boletus_edulis", level: "high" }],
  match: true,
  twin_alert: false,
};

function body(overrides: Record<string, unknown> = {}) {
  return {
    client_id: CLIENT,
    path: DRAFT,
    lat: KYIV.lat,
    lng: KYIV.lng,
    captured_at: "2026-11-10T09:30:00Z",
    visibility: "private",
    retain_local_photo: true,
    species_id: null,
    ...(overrides.visibility === "public" ? { ai_check: AI_OK } : {}),
    ...overrides,
  };
}

interface RunOptions {
  isAnonymous?: boolean;
  files?: Record<string, Uint8Array>;
  storage?: ReturnType<typeof mockStorage>;
  thumbnail?: (bytes: Uint8Array, format: "jpeg" | "png" | "webp") => Promise<Uint8Array>;
}

async function run(d: ReturnType<typeof mockDb>, r: Request, opts: RunOptions = {}) {
  const s = opts.storage ?? mockStorage(opts.files ?? { [DRAFT]: buildJpeg() });
  const res = await handle((x) =>
    handlePicks(x, {
      db: d,
      storage: s.storage,
      verify: verifyAs(USER, opts.isAnonymous ?? false),
      fuzzSecret: SECRET,
      now: () => NOW,
      newId: () => PICK_ID,
      // These fixtures are marker-only images, not real decodable photos.
      // Codec tests and real HTTP smoke separately exercise real images.
      makePrivateThumbnail: opts.thumbnail ?? ((bytes, format) => Promise.resolve(format === "jpeg" ? bytes : buildJpeg())),
    })
  )(r);
  return { res, json: res.status === 204 ? null : await res.json(), ...s };
}

const find = (d: ReturnType<typeof mockDb>, key: string): Call | undefined => d.calls.find((c) => c.key === key);
const createArgs = (d: ReturnType<typeof mockDb>) => find(d, "rpc.create_pick_guarded")!.args[0] as Record<string, unknown>;

// ─── Маршрути ───────────────────────────────────────────────────────────────

Deno.test("v1-picks: маршрути", () => {
  assertEquals(parsePicksRoute(new URL("http://x/v1-picks")), { kind: "create" });
  assertEquals(parsePicksRoute(new URL("http://x/v1-picks/")), { kind: "create" });
  assertEquals(parsePicksRoute(new URL("http://x/functions/v1/v1-picks/upload-url")), { kind: "upload-url" });
  assertEquals(parsePicksRoute(new URL("http://x/v1-picks/upload-url/")), { kind: "upload-url" });
  assertEquals(parsePicksRoute(new URL("http://x/v1-picks/map?bbox=1,2,3,4")), { kind: "map" });
  assertEquals(parsePicksRoute(new URL(`http://x/v1-picks/${PICK_ID.toUpperCase()}`)), { kind: "card", id: PICK_ID });
});

Deno.test("v1-picks: невідомий шлях → 404, не-POST → 405, rate limit → 429", async () => {
  assertEquals((await run(db(), req("POST", "http://localhost/v1-picks/unknown", {}))).res.status, 404);
  assertEquals((await run(db(), req("POST", "http://localhost/v1-picks/a/b", {}))).res.status, 404);
  assertEquals((await run(db(), req("GET", CREATE))).res.status, 405);
  assertEquals((await run(db(), req("GET", UPLOAD))).res.status, 405);
  assertEquals((await run(db(), req("POST", "http://localhost/v1-picks/map", {}))).res.status, 405);
  assertEquals((await run(db(), req("POST", `http://localhost/v1-picks/${PICK_ID}`, {}))).res.status, 405);

  const limited = await run(db(RL_BLOCKED), req("POST", CREATE, body()));
  assertEquals(limited.res.status, 429);
  assertEquals(limited.json.error, "rate_limited");
  assertEquals(limited.res.headers.get("Retry-After"), "60");
});

// ─── B3.0: upload-url ───────────────────────────────────────────────────────

const uploadBody = (o: Record<string, unknown> = {}) => ({
  client_id: CLIENT,
  content_type: "image/jpeg",
  size_bytes: 1_500_000,
  ...o,
});

Deno.test("upload-url: 200 — посилання, шлях <user_id>/<client_id>.jpg, токен, термін дії", async () => {
  const { res, json, calls } = await run(db(), req("POST", UPLOAD, uploadBody()));
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("Cache-Control"), "private, no-store");
  assertEquals(json.data.path, DRAFT);
  assertEquals(json.data.token, "token-1");
  assert(json.data.upload_url.includes(`/object/upload/sign/mushroom-photos/${DRAFT}?token=token-1`));
  assertEquals(json.data.expires_at, "2026-11-10T14:00:00.000Z"); // 2 години
  assertEquals(calls, [{ op: "sign", path: DRAFT, options: { upsert: true } }]);
});

Deno.test("upload-url: розширення шляху — за типом фото", async () => {
  const png = await run(db(), req("POST", UPLOAD, uploadBody({ content_type: "image/png" })));
  assertEquals(png.json.data.path, `${USER}/${CLIENT}.png`);
  const webp = await run(db(), req("POST", UPLOAD, uploadBody({ content_type: "image/webp" })));
  assertEquals(webp.json.data.path, `${USER}/${CLIENT}.webp`);
});

Deno.test("upload-url: розмір > 5 МіБ → 400 photo_too_large; рівно 5 МіБ — можна", async () => {
  const big = await run(db(), req("POST", UPLOAD, uploadBody({ size_bytes: 5_242_881 })));
  assertEquals(big.res.status, 400);
  assertEquals(big.json.error, "photo_too_large");
  assertEquals(big.calls.length, 0);

  const edge = await run(db(), req("POST", UPLOAD, uploadBody({ size_bytes: 5_242_880 })));
  assertEquals(edge.res.status, 200);
});

Deno.test("upload-url: інший тип файлу → 400 invalid_photo_format", async () => {
  for (const content_type of ["image/gif", "application/pdf", "image/heic", "", undefined, 42]) {
    const { res, json, calls } = await run(db(), req("POST", UPLOAD, uploadBody({ content_type })));
    assertEquals(res.status, 400, String(content_type));
    assertEquals(json.error, "invalid_photo_format");
    assertEquals(calls.length, 0);
  }
});

Deno.test("upload-url: повтор з тим самим client_id → нове посилання на той самий шлях", async () => {
  const s = mockStorage();
  const first = await run(db(), req("POST", UPLOAD, uploadBody()), { storage: s });
  const second = await run(db(), req("POST", UPLOAD, uploadBody()), { storage: s });
  assertEquals(second.res.status, 200);
  assertEquals(second.json.data.path, first.json.data.path);
  assert(second.json.data.upload_url !== first.json.data.upload_url);
  // upsert: повторне завантаження на той самий шлях дозволене
  assertEquals(s.calls.map((c) => c.options), [{ upsert: true }, { upsert: true }]);
});

Deno.test("upload-url: добовий ліміт файлів → 429, збій перевірки → 500; посилання не видається", async () => {
  const up = { client_id: CLIENT, content_type: "image/jpeg", size_bytes: 1000 };
  for (const [reply, status] of [[{ data: false, error: null }, 429], [{ data: null, error: { message: "x" } }, 500]] as const) {
    const d = db({ "rpc.take_pick_upload": reply });
    const { res, calls } = await run(d, req("POST", UPLOAD, up));
    assertEquals(res.status, status);
    assertEquals(find(d, "rpc.take_pick_upload")?.args[0], { p_user_id: USER, p_path: DRAFT });
    assertEquals(calls.filter((c) => c.op === "sign").length, 0);
  }
});

Deno.test("upload-url: без токена або з недійсним → 401", async () => {
  const noToken = new Request(UPLOAD, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(uploadBody()),
  });
  const a = await run(db(), noToken);
  assertEquals(a.res.status, 401);
  assertEquals(a.json.error, "unauthorized");
  assertEquals(a.calls.length, 0);

  const s = mockStorage();
  const res = await handle((x) =>
    handlePicks(x, { db: db(), storage: s.storage, verify: verifyNone, fuzzSecret: SECRET })
  )(req("POST", UPLOAD, uploadBody()));
  assertEquals(res.status, 401);
  assertEquals(s.calls.length, 0);
});

Deno.test("upload-url: гість теж може (приватні точки, ADR-001)", async () => {
  const { res } = await run(db(), req("POST", UPLOAD, uploadBody()), { isAnonymous: true });
  assertEquals(res.status, 200);
});

Deno.test("upload-url: без Home Region → 409 home_region_required", async () => {
  const d = db({ "users.select": { data: { home_region_id: null }, error: null } });
  const { res, json, calls } = await run(d, req("POST", UPLOAD, uploadBody()));
  assertEquals(res.status, 409);
  assertEquals(json.error, "home_region_required");
  assertEquals(calls.length, 0);
});

Deno.test("upload-url: некоректні client_id / size_bytes / тіло → 422 validation_error", async () => {
  for (
    const bad of [
      uploadBody({ client_id: "not-a-uuid" }),
      uploadBody({ client_id: undefined }),
      uploadBody({ size_bytes: "1000" }),
      uploadBody({ size_bytes: 0 }),
      uploadBody({ size_bytes: 10.5 }),
      [1, 2],
      "text",
    ]
  ) {
    const { res, json } = await run(db(), req("POST", UPLOAD, bad));
    assertEquals(res.status, 422, JSON.stringify(bad));
    assertEquals(json.error, "validation_error");
    assert(/[а-яіїє]/i.test(json.message), "message українською");
  }
});

Deno.test("upload-url: client_id у верхньому регістрі → шлях у нижньому", async () => {
  const { json } = await run(db(), req("POST", UPLOAD, uploadBody({ client_id: CLIENT.toUpperCase() })));
  assertEquals(json.data.path, DRAFT);
});

Deno.test("upload-url: термін дії береться з токена Storage (JWT exp)", () => {
  const b64 = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  const jwt = `${b64({ alg: "HS256" })}.${b64({ exp: 1794312000 })}.sig`;
  assertEquals(uploadUrlExpiresAt(jwt, NOW), new Date(1794312000 * 1000).toISOString());
  assertEquals(uploadUrlExpiresAt("opaque-token", NOW), "2026-11-10T14:00:00.000Z");
});

// ─── B3.1: створення точки ──────────────────────────────────────────────────

Deno.test("create: приватна точка «Не знаю» → 201, підписи з сервера, без display_geom", async () => {
  const d = db();
  const { res, json, store } = await run(d, req("POST", CREATE, body({ description: "  Під сосною  " })));
  assertEquals(res.status, 201);
  assertEquals(json, {
    data: { id: PICK_ID, visibility: "private", status_label: "Приватна точка", marker_color: "#8e24aa" },
  });

  const p = createArgs(d);
  assertEquals(p.p_id, PICK_ID);
  assertEquals(p.p_user_id, USER);
  assertEquals(p.p_client_id, CLIENT);
  assertEquals([p.p_lat, p.p_lng], [KYIV.lat, KYIV.lng]);
  assertEquals(p.p_visibility, "private");
  assertEquals(p.p_species_id, null);
  assertEquals(p.p_description, "Під сосною");
  assertEquals(p.p_captured_at, "2026-11-10T09:30:00.000Z");
  assertEquals(p.p_twin_alert, false);
  assertEquals(p.p_photo_path, FINAL);
  // display_geom — тільки для public
  assertEquals([p.p_display_lat, p.p_display_lng], [null, null]);

  // фото: очищена копія в захищеній теці, чернетку видалено
  assert(store.has(FINAL));
  assertEquals(store.has(DRAFT), false);
});

Deno.test("create: публічна точка → 201 «Перевіряється», зсув 300–500 м, точних координат у відповіді немає", async () => {
  const d = db();
  const { res, json } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })));
  assertEquals(res.status, 201);
  assertEquals(json, {
    data: { id: PICK_ID, visibility: "public", status_label: "Перевіряється", marker_color: "#9e9e9e" },
  });
  const text = JSON.stringify(json);
  assertEquals(text.includes(String(KYIV.lat)) || text.includes(String(KYIV.lng)), false);

  const p = createArgs(d);
  assertEquals(p.p_species_id, "boletus_edulis");
  const shift = distanceM(KYIV.lat, KYIV.lng, p.p_display_lat as number, p.p_display_lng as number);
  assert(shift >= 300 && shift <= 500, `shift ${shift} m`);
  // точне місце зберігається окремо — для автора і прогнозу
  assertEquals([p.p_lat, p.p_lng], [KYIV.lat, KYIV.lng]);
});

Deno.test("create: поруч уже є своя публічна точка — зсув той самий, що й у неї", async () => {
  const d = db({ "rpc.pick_neighbour_displays": { data: [{ lat: 50.4531, lng: 30.5211, label_lat: 50.4531, label_lng: 30.5211, shift_m: 400, own: false }], error: null } });
  await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })));
  assertEquals([createArgs(d).p_display_lat, createArgs(d).p_display_lng], [50.4531, 30.5211]);
  assertEquals(find(d, "rpc.pick_neighbour_displays")?.args[0], { p_user_id: USER, p_lat: KYIV.lat, p_lng: KYIV.lng, p_pick_id: null });
  // не дізналися про сусідів — точку не публікуємо
  for (const bad of [{ data: null, error: { message: "x" } }, { data: null, error: null }]) {
    const down = db({ "rpc.pick_neighbour_displays": bad });
    assertEquals((await run(down, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })))).res.status, 500);
    assertEquals(find(down, "rpc.create_pick_guarded"), undefined);
  }
});

Deno.test("create: поки рахували, поруч з'явилася інша своя точка, — місце рахуємо знову, з її зсувом", async () => {
  const neighbour = { lat: 50.4531, lng: 30.5211, label_lat: 50.4531, label_lng: 30.5211, shift_m: 400, own: false };
  const publish = body({ visibility: "public", species_id: "boletus_edulis" });
  const changed = { data: { allowed: false, created: false, code: "shift_changed" }, error: null };
  let asked = 0, written = 0;
  const d = db({
    "rpc.pick_neighbour_displays": () => ({ data: asked++ === 0 ? [] : [neighbour], error: null }),
    "rpc.create_pick_guarded": () => written++ === 0
      ? changed
      : { data: { allowed: true, created: true, pick: { id: PICK_ID, pick_type: "public", verification_status: "pending" } }, error: null },
  });
  const r = await run(d, req("POST", CREATE, publish));
  const tries = d.calls.filter((c) => c.key === "rpc.create_pick_guarded").map((c) => c.args[0] as Record<string, unknown>);
  assertEquals([r.res.status, tries.length, [...r.store.keys()]], [201, 2, [tries[0].p_photo_path]]);
  // базі — саме те, на що спирався розрахунок
  assertEquals(tries.map((t) => t.p_shift_seen), [[], [neighbour]].map((known) => ({ lat: KYIV.lat, lng: KYIV.lng, pick_id: null, known })));
  assertEquals([tries[1].p_display_lat, tries[1].p_display_lng, tries[1].p_id], [neighbour.lat, neighbour.lng, tries[0].p_id]);

  // змінюється щоразу — не безкінечно: точки немає, фото прибрано, людина може повторити
  const busy = db({ "rpc.create_pick_guarded": changed });
  const b = await run(busy, req("POST", CREATE, publish));
  assertEquals([b.res.status, b.json.error, [...b.store.keys()]], [503, "try_again", [DRAFT]]);
  assertEquals(busy.calls.filter((c) => c.key === "rpc.create_pick_guarded").length, 5);
});

Deno.test("create: контур лісу — показане місце в лісі; приватній точці контур не потрібен", async () => {
  // вузька смуга лісу на схід: звичайний зсув туди влучає рідко
  const strip = [[[KYIV.lng - 0.0005, KYIV.lat - 0.0005], [KYIV.lng + 0.009, KYIV.lat - 0.0005], [KYIV.lng + 0.009, KYIV.lat + 0.0005], [KYIV.lng - 0.0005, KYIV.lat + 0.0005]]];
  const d = db();
  await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", forest_contour: strip })));
  const p = createArgs(d);
  assert((p.p_display_lng as number) > KYIV.lng + 0.003 && Math.abs((p.p_display_lat as number) - KYIV.lat) <= 0.0005, JSON.stringify(p));
  const shift = distanceM(KYIV.lat, KYIV.lng, p.p_display_lat as number, p.p_display_lng as number);
  assert(shift >= 300 && shift <= 500, `shift ${shift} m`);
  // хибний контур точку не губить
  for (const bad of ["x", [[]], [[[1, 2], [3, 4], [5, 6]]], {}]) {
    const other = db();
    assertEquals((await run(other, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", forest_contour: bad })))).res.status, 201);
  }
  const priv = db();
  await run(priv, req("POST", CREATE, body({ forest_contour: strip })));
  assertEquals(find(priv, "rpc.pick_neighbour_displays"), undefined);
});

Deno.test("create: зсув публічної точки стабільний для того самого місця", async () => {
  const a = db();
  const b = db();
  const input = body({ visibility: "public", species_id: "boletus_edulis" });
  await run(a, req("POST", CREATE, input));
  await run(b, req("POST", CREATE, input));
  assertEquals(
    [createArgs(a).p_display_lat, createArgs(a).p_display_lng],
    [createArgs(b).p_display_lat, createArgs(b).p_display_lng],
  );
});

Deno.test("create: гість + public → 403 registration_required (до решти перевірок)", async () => {
  const d = db();
  const { res, json, calls } = await run(
    d,
    req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })),
    { isAnonymous: true },
  );
  assertEquals(res.status, 403);
  assertEquals(json.error, "registration_required");
  assert(json.message.length > 0);
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
  assertEquals(calls.length, 0);

  // навіть якщо решта тіла некоректна — гість спершу бачить «потрібна реєстрація»
  const bad = await run(db(), req("POST", CREATE, { visibility: "public" }), { isAnonymous: true });
  assertEquals(bad.json.error, "registration_required");
});

Deno.test("create: гість + private → 201", async () => {
  const { res } = await run(db(), req("POST", CREATE, body()), { isAnonymous: true });
  assertEquals(res.status, 201);
});

Deno.test("create: «Не знаю» + public → 422 species_required", async () => {
  for (const species_id of [null, undefined]) {
    const d = db();
    const { res, json, calls } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id })));
    assertEquals(res.status, 422);
    assertEquals(json.error, "species_required");
    assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
    assertEquals(calls.length, 0);
  }
});

Deno.test("create: вид, якого немає в довіднику → 422 unknown_species", async () => {
  const d = db({ "mushroom_catalog.select": { data: null, error: null } });
  const { res, json } = await run(d, req("POST", CREATE, body({ species_id: "amanita_fantastica" })));
  assertEquals(res.status, 422);
  assertEquals(json.error, "unknown_species");
  assertEquals(find(d, "mushroom_catalog.select")!.filters, [["id", "amanita_fantastica"]]);
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: повтор client_id → 200 з тією самою точкою, без другої вставки", async () => {
  const d = db({
    "mushroom_picks.select": {
      data: { id: "77777777-7777-4777-8777-777777777777", pick_type: "public", verification_status: "verified" },
      error: null,
    },
  });
  const { res, json, calls, store } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })));
  assertEquals(res.status, 200);
  assertEquals(json.data, {
    id: "77777777-7777-4777-8777-777777777777",
    visibility: "public",
    status_label: "Підтверджено",
    marker_color: "#43a047",
    photo_matches: null, // точку створено до появи відбитка — порівняти ні з чим
  });
  assertEquals(find(d, "mushroom_picks.select")!.filters, [["user_id", USER], ["client_id", CLIENT]]);
  // нічого не вставлялось і фото не чіпалось; ліміт на повтор не діє
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
  assertEquals(find(d, "rpc.can_create_pick"), undefined);
  assertEquals(calls.length, 0);
  assert(store.has(DRAFT));
});

Deno.test("create: паралельний повтор (БД каже created = false) → 200, зайве фото прибрано", async () => {
  const d = db({
    "rpc.create_pick_guarded": {
      data: {
        allowed: true,
        created: false,
        pick: { id: "77777777-7777-4777-8777-777777777777", pick_type: "private", verification_status: "pending" },
      },
      error: null,
    },
  });
  const { res, json, store } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 200);
  assertEquals(json.data.id, "77777777-7777-4777-8777-777777777777");
  assertEquals(store.has(FINAL), false);
});

Deno.test("create: фото не завантажено → 422 photo_not_uploaded", async () => {
  const d = db();
  const { res, json } = await run(d, req("POST", CREATE, body()), { files: {} });
  assertEquals(res.status, 422);
  assertEquals(json.error, "photo_not_uploaded");
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: чернетки вже немає, бо точку створив паралельний запит → 200", async () => {
  let selects = 0;
  const d = db({
    "mushroom_picks.select": () => ({
      data: ++selects === 1 ? null : { id: PICK_ID, pick_type: "private", verification_status: "pending" },
      error: null,
    }),
  });
  const { res, json } = await run(d, req("POST", CREATE, body()), { files: {} });
  assertEquals(res.status, 200);
  assertEquals(json.data.id, PICK_ID);
});

Deno.test("create: збій Storage (5xx) → 500 storage_error, а не «фото не завантажено»", async () => {
  const s = mockStorage({}, { download: { status: 503, message: "unavailable" } });
  const { res, json } = await run(db(), req("POST", CREATE, body()), { storage: s });
  assertEquals(res.status, 500);
  assertEquals(json.error, "storage_error");
});

Deno.test("create: чужий path → 403 forbidden", async () => {
  const d = db();
  const { res, json, calls } = await run(d, req("POST", CREATE, body({ path: `${OTHER}/${CLIENT}.jpg` })), {
    files: { [`${OTHER}/${CLIENT}.jpg`]: buildJpeg() },
  });
  assertEquals(res.status, 403);
  assertEquals(json.error, "forbidden");
  assertEquals(calls.length, 0); // чужий файл навіть не читається
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: path не з upload-url (інша назва, тека picks/, вихід із теки) → 422", async () => {
  for (
    const path of [
      `${USER}/${OTHER}.jpg`, // чужий client_id — це могло б зачепити інше фото
      `picks/${CLIENT}.jpg`,
      `${USER}/../${OTHER}/${CLIENT}.jpg`,
      `${USER}/${CLIENT}.gif`,
      `${USER}/${CLIENT}`,
      "",
      42,
    ]
  ) {
    const { res, json, calls } = await run(db(), req("POST", CREATE, body({ path })));
    assertEquals(res.status, 422, String(path));
    assertEquals(json.error, "validation_error");
    assertEquals(calls.length, 0);
  }
});

Deno.test("create: точка поза областю користувача → 403 outside_home_region", async () => {
  const d = db({ "rpc.point_in_region": { data: false, error: null } });
  const { res, json, calls } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 403);
  assertEquals(json.error, "outside_home_region");
  assertEquals(find(d, "rpc.point_in_region")!.args[0], { lat: KYIV.lat, lng: KYIV.lng, region_id: 10 });
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
  assertEquals(calls.length, 0);
});

Deno.test("create: без Home Region → 409 home_region_required", async () => {
  const d = db({ "users.select": { data: { home_region_id: null }, error: null } });
  const { res, json } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 409);
  assertEquals(json.error, "home_region_required");
});

Deno.test("create: добовий ліміт → 429 daily_limit_reached з текстом із БД", async () => {
  const message = "Ліміт — 5 приватних точок на добу. Спробуйте пізніше.";
  const d = db({ "rpc.can_create_pick": { data: [{ allowed: false, code: "daily_limit_reached", message }], error: null } });
  const { res, json, calls } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 429);
  assertEquals(json, { error: "daily_limit_reached", message });
  assertEquals(find(d, "rpc.can_create_pick")!.args[0], { p_user_id: USER, p_visibility: "private" });
  // відмова — до роботи з файлом
  assertEquals(calls.length, 0);
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: ліміти ADR-019 — 5 приватних одночасно й тижневі → 429 з текстом із БД", async () => {
  for (const code of ["private_limit_reached", "weekly_limit_reached"]) {
    const message = "Текст ліміту з БД";
    const d = db({ "rpc.can_create_pick": { data: [{ allowed: false, code, message }], error: null } });
    const { res, json, calls } = await run(d, req("POST", CREATE, body()));
    assertEquals([res.status, json], [429, { error: code, message }]);
    assertEquals(calls.length, 0); // відмова — до роботи з файлом
  }
});

Deno.test("create: public нижче рівня «Лісовик» → 403 level_required", async () => {
  const message = "Публічні точки — з рівня Лісовик. Поки що зробіть приватний тук-тук.";
  const d = db({ "rpc.can_create_pick": { data: [{ allowed: false, code: "level_required", message }], error: null } });
  const { res, json } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })));
  assertEquals(res.status, 403);
  assertEquals(json, { error: "level_required", message });
});

Deno.test("create: ліміт вичерпав паралельний запит (відмова під час вставки) → 429, фото прибрано", async () => {
  const d = db({
    "rpc.create_pick_guarded": {
      data: { allowed: false, created: false, code: "daily_limit_reached", message: "Ліміт" },
      error: null,
    },
  });
  const { res, json, store } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 429);
  assertEquals(json.error, "daily_limit_reached");
  assertEquals(store.has(FINAL), false);
  assert(store.has(DRAFT)); // чернетка лишається — точку можна створити пізніше
});

Deno.test("create: verification завжди pending — навіть з ідеальним EXIF і підказкою ШІ «збігається»", async () => {
  const d = db();
  const photo = jpegWithExif({ ...KYIV, dateTimeOriginal: "2026:11:10 09:30:00" });
  const { res, json } = await run(
    d,
    req("POST", CREATE, body({
      visibility: "public",
      species_id: "boletus_edulis",
      ai_check: { model_version: "bioclip2-int8-1", top: [{ species_id: "boletus_edulis", level: "high" }], match: true, twin_alert: false },
    })),
    { files: { [DRAFT]: photo } },
  );
  assertEquals(res.status, 201);
  assertEquals(json.data.status_label, "Перевіряється");
  const p = createArgs(d);
  // EXIF справді пройшов перевірку…
  assertEquals((p.p_ai_check as Record<string, unknown>).exif, { has_exif: true, verified: true, reason: null });
  // …але обробник не передає в БД жодного статусу: 'pending' виставляє сама create_pick
  assertEquals(Object.keys(p).filter((k) => /status|verif/i.test(k)), []);
  assertEquals(JSON.stringify(p).includes('"verified":true,"reason":null}'), true);
  assertEquals(Object.values(p).includes("verified"), false);
});

Deno.test("create: EXIF вирізається — у збереженому фото немає GPS; результат перевірки — в ai_check", async () => {
  const d = db();
  const photo = jpegWithExif({ ...KYIV, dateTimeOriginal: "2026:11:10 09:30:00", orientation: 6 });
  const { res, store, calls } = await run(d, req("POST", CREATE, body()), { files: { [DRAFT]: photo } });
  assertEquals(res.status, 201);

  const saved = store.get(FINAL)!;
  assert(saved.length < photo.length);
  assertEquals(includesAscii(saved, "2026:11:10"), false);
  assertEquals(includesAscii(saved, "GPS"), false);
  assertEquals(Array.from(saved.subarray(0, 3)), [0xff, 0xd8, 0xff]);
  assertEquals(calls.find((c) => c.op === "upload"), {
    op: "upload",
    path: FINAL,
    options: { contentType: "image/jpeg", upsert: true },
  });
  assertEquals((createArgs(d).p_ai_check as Record<string, unknown>).exif, {
    has_exif: true,
    verified: true,
    reason: null,
  });
});

Deno.test("create: EXIF з іншим місцем — точка створюється, але ai_check.exif.verified = false", async () => {
  const d = db();
  const photo = jpegWithExif({ lat: 49.0, lng: 24.0, dateTimeOriginal: "2026:11:10 09:30:00" });
  const { res } = await run(d, req("POST", CREATE, body()), { files: { [DRAFT]: photo } });
  assertEquals(res.status, 201);
  assertEquals((createArgs(d).p_ai_check as Record<string, unknown>).exif, {
    has_exif: true,
    verified: false,
    reason: "gps_mismatch",
  });
});

Deno.test("create: фото без EXIF → ai_check.exif.has_exif = false", async () => {
  const d = db();
  await run(d, req("POST", CREATE, body()));
  const { photo_sha256, ...ai } = createArgs(d).p_ai_check as Record<string, unknown>;
  assertEquals(typeof photo_sha256, "string");
  assertEquals(ai, { exif: { has_exif: false, verified: false, reason: null }, location: { mocked: null } });
});

Deno.test("create: формат визначається за вмістом файлу, а не за назвою", async () => {
  const d = db();
  const { res, store, calls } = await run(d, req("POST", CREATE, body()), { files: { [DRAFT]: buildPng() } });
  assertEquals(res.status, 201);
  assertEquals(createArgs(d).p_photo_path, FINAL);
  assert(store.has(FINAL));
  assertEquals(calls.find((c) => c.op === "upload")!.options, { contentType: "image/jpeg", upsert: true });
});

Deno.test("create: файл — не зображення → 400 invalid_photo_format, чернетку видалено", async () => {
  const d = db();
  const { res, json, store } = await run(d, req("POST", CREATE, body()), {
    files: { [DRAFT]: enc.encode("<html><script>alert(1)</script></html>") },
  });
  assertEquals(res.status, 400);
  assertEquals(json.error, "invalid_photo_format");
  assertEquals(store.size, 0);
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: файл більший за 5 МіБ → 400 photo_too_large", async () => {
  const d = db();
  const huge = concat(buildJpeg(), new Uint8Array(5 * 1024 * 1024));
  const { res, json, store } = await run(d, req("POST", CREATE, body()), { files: { [DRAFT]: huge } });
  assertEquals(res.status, 400);
  assertEquals(json.error, "photo_too_large");
  assertEquals(store.size, 0);
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: збій очищення Storage не записує object path або user id у лог", async () => {
  const s = mockStorage(
    { [DRAFT]: buildJpeg() },
    { remove: { message: "remove failed", path: DRAFT, user_id: USER } },
  );
  const warnings: string[] = [];
  const originalWarn = console.warn;
  console.warn = (...args: unknown[]) => warnings.push(args.map(String).join(" "));
  try {
    const { res } = await run(db(), req("POST", CREATE, body()), { storage: s });
    assertEquals(res.status, 201);
  } finally {
    console.warn = originalWarn;
  }

  assertEquals(warnings.length, 1);
  const output = warnings.join(" ");
  assertEquals(output.includes(DRAFT), false);
  assertEquals(output.includes(USER), false);
  assertEquals(output.includes(CLIENT), false);
});

Deno.test("create: помилка БД під час вставки → 500, записане фото прибрано", async () => {
  const d = db({ "rpc.create_pick_guarded": { data: null, error: { code: "23514", message: "boom" } } });
  const { res, json, store } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 500);
  assertEquals(json.error, "db_error");
  assertEquals(JSON.stringify(json).includes("boom"), false);
  assertEquals(store.has(FINAL), false);
  assert(store.has(DRAFT));
});

Deno.test("create: обрив зв'язку з БД — невідомо, чи точку створено → 500, фото лишається (прибере планове очищення)", async () => {
  const d = db({ "rpc.create_pick_guarded": () => { throw new Error("connection reset"); } });
  const { res, json, store } = await run(d, req("POST", CREATE, body()));
  assertEquals(res.status, 500);
  assertEquals(json.error, "db_error");
  assert(store.has(FINAL));
  assert(store.has(DRAFT));
});

Deno.test("create: точку записано, а відповідь БД загубилась → 201, фото на місці", async () => {
  for (const lost of [() => { throw new Error("connection reset"); }, { data: null, error: { code: "PGRST001", message: "x" } }]) {
    const d = db({
      "rpc.create_pick_guarded": lost,
      "mushroom_picks.select": (call: Call) => ({
        data: call.filters.some(([k]) => k === "id") ? { id: PICK_ID, pick_type: "private", verification_status: "pending" } : null,
        error: null,
      }),
    });
    const { res, json, store } = await run(d, req("POST", CREATE, body()));
    assertEquals([res.status, json.data.id], [201, PICK_ID]);
    assertEquals([store.has(FINAL), store.has(DRAFT)], [true, false]);
  }
});

Deno.test("create: повтор повідомляє, яке фото збережено, і дозараховує підтвердження, яке не встигло", async () => {
  const run1 = async (reply_to: string | null, target: string | undefined = OTHER) => {
    const d = db({
      "mushroom_picks.select": { data: { id: PICK_ID, pick_type: "public", verification_status: "pending", captured_at: "2026-11-10T09:30:00+00:00", reply_to, ai_check: { reply_target: target } }, error: null },
      "rpc.confirm_pick": { data: { ok: true, counted: true }, error: null },
      "pick_confirmations.select": { data: { counted: false, reason: "too_far" }, error: null },
    });
    return { d, ...(await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", reply_to: OTHER })))) };
  };
  const late = await run1(null);
  assertEquals(late.json.data.captured_at, "2026-11-10T09:30:00+00:00");
  assertEquals(late.json.data.confirmation.counted, true);
  const done = await run1(OTHER);
  // уже записано — віддаємо справжній результат, а не припускаємо «зараховано»
  assertEquals([done.json.data.confirmation.counted, done.json.data.confirmation.label.includes("200 м")], [false, true]);
  assertEquals(find(done.d, "rpc.confirm_pick"), undefined);
  // точку створено без відповіді або як відповідь на іншу — повтор із новим reply_to нічого не підтверджує
  for (const target of ["", "99999999-9999-4999-8999-999999999999"]) {
    const other = await run1(null, target);
    assertEquals([other.res.status, other.json.data.confirmation, find(other.d, "rpc.confirm_pick")], [200, undefined, undefined]);
  }
});

Deno.test("create: повтор із тим самим часом зйомки, але іншим файлом → photo_matches = false", async () => {
  const first = db();
  await run(first, req("POST", CREATE, body()));
  const saved = createArgs(first).p_ai_check as Record<string, unknown>;
  assert(/^[0-9a-f]{64}$/.test(String(saved.photo_sha256)));
  const row = (ai_check: unknown) => ({ id: PICK_ID, pick_type: "private", verification_status: "pending", captured_at: "2026-11-10T09:30:00+00:00", reply_to: null, ai_check });
  const again = async (files: Record<string, Uint8Array> | undefined, ai_check: unknown = saved) =>
    (await run(db({ "mushroom_picks.select": { data: row(ai_check), error: null } }), req("POST", CREATE, body()), files ? { files } : {})).json.data.photo_matches;
  assertEquals(await again(undefined), true);
  const other = new Uint8Array([...buildJpeg()]);
  other[other.length - 3] ^= 1;
  assertEquals(await again({ [DRAFT]: other }), false);
  // файлу немає або точку створено до появи відбитка — не вигадуємо
  assertEquals([await again({}), await again(undefined, {}), await again(undefined, null)], [null, null, null]);

  // Паралельний запит створив точку, поки ми перевіряли фото, — та сама повна відповідь.
  let reads = 0;
  const race = db({
    "mushroom_picks.select": () => ({ data: reads++ === 0 ? null : row({ photo_sha256: "0".repeat(64) }), error: null }),
    "rpc.create_pick_guarded": { data: { allowed: true, created: false, pick: { id: PICK_ID, pick_type: "private", verification_status: "pending" } }, error: null },
  });
  const r = await run(race, req("POST", CREATE, body()));
  assertEquals([r.res.status, r.json.data.photo_matches, r.json.data.captured_at], [200, false, "2026-11-10T09:30:00+00:00"]);
});

const sha = async (b: Uint8Array) =>
  Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", b as BufferSource)), (x) => x.toString(16).padStart(2, "0")).join("");

Deno.test("create: дві спроби одночасно з різними фото — відповідь про фото саме цього запиту, хоч файл уже замінено чи прибрано", async () => {
  const mine = buildJpeg(), other = new Uint8Array([...mine]);
  other[other.length - 3] ^= 1;
  const [A, B] = [await sha(mine), await sha(other)];
  /** Інша спроба створила точку з фото [saved], поки ця перевіряла своє; за посиланням тепер [left]. */
  const lose = async (saved: string, declared: string | undefined, left: Uint8Array | null) => {
    const store = mockStorage({ [DRAFT]: mine });
    let reads = 0;
    const d = db({
      "mushroom_picks.select": () => ({
        data: reads++ === 0 ? null : { id: PICK_ID, pick_type: "private", verification_status: "pending", captured_at: "2026-11-10T09:30:00+00:00", reply_to: null, ai_check: { photo_sha256: saved } },
        error: null,
      }),
      "rpc.create_pick_guarded": () => {
        if (left) store.store.set(DRAFT, left); else store.store.delete(DRAFT);
        return { data: { allowed: true, created: false, pick: { id: PICK_ID, pick_type: "private", verification_status: "pending" } }, error: null };
      },
    });
    const r = await run(d, req("POST", CREATE, body({ photo_sha256: declared })), { storage: store });
    assertEquals(r.res.status, 200);
    return r.json.data.photo_matches;
  };
  for (const declared of [A, undefined]) { // і новий застосунок, і старий
    assertEquals([await lose(B, declared, null), await lose(B, declared, other), await lose(A, declared, null)], [false, false, true]);
  }

  // Повтор після втраченої відповіді: файл уже прибрано, але відбиток каже все потрібне.
  const again = async (photo_sha256: string) =>
    (await run(db({ "mushroom_picks.select": { data: { id: PICK_ID, pick_type: "private", verification_status: "pending", ai_check: { photo_sha256: A } }, error: null } }),
      req("POST", CREATE, body({ photo_sha256 })), { files: {} })).json.data.photo_matches;
  assertEquals([await again(A), await again(B)], [true, false]);
});

Deno.test("create: за посиланням лежить інше фото, ніж надсилав цей запит, → точку не створено", async () => {
  const d = db();
  const r = await run(d, req("POST", CREATE, body({ photo_sha256: "0".repeat(64) })));
  assertEquals([r.res.status, r.json.error, find(d, "rpc.create_pick_guarded")], [422, "photo_not_uploaded", undefined]);
  assertEquals((await run(db(), req("POST", CREATE, body({ photo_sha256: await sha(buildJpeg()) })))).res.status, 201);
  assertEquals((await run(db(), req("POST", CREATE, body({ photo_sha256: "ABC" })))).res.status, 422);
});

Deno.test("create: підтвердження обірвалось — одна повторна спроба; записане першою не втрачається", async () => {
  const already = { ok: false, code: "already_confirmed", message: "Ви вже підтвердили цю точку" };
  for (const [second, saved, counted] of [
    [{ ok: true, counted: true }, null, true],
    [already, { counted: true, reason: null }, true],
    [already, { counted: false, reason: "pair_limit" }, false], // перша спроба записала відмову
    [already, null, false], // підтвердила інша знахідка
  ] as const) {
    let n = 0;
    const d = db({
      "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
      "pick_confirmations.select": { data: saved, error: null },
      "rpc.confirm_pick": () => ++n === 1 ? { data: null, error: { message: "fetch failed" } } : { data: second, error: null },
    });
    const { res, json } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", reply_to: OTHER })));
    assertEquals([res.status, json.data.confirmation.counted, n], [201, counted, 2]);
  }
});

Deno.test("create: помилка Storage у старому форматі SDK (originalError.status) → 500 storage_error", async () => {
  const s = mockStorage({}, { download: { name: "StorageUnknownError", originalError: { status: 502 } } });
  const { res, json } = await run(db(), req("POST", CREATE, body()), { storage: s });
  assertEquals(res.status, 500);
  assertEquals(json.error, "storage_error");
});

Deno.test("create: не вдалося записати фото → 500 storage_error, вставки немає", async () => {
  const d = db();
  const s = mockStorage({ [DRAFT]: buildJpeg() }, { upload: { message: "disk full" } });
  const { res, json } = await run(d, req("POST", CREATE, body()), { storage: s });
  assertEquals(res.status, 500);
  assertEquals(json.error, "storage_error");
  assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
});

Deno.test("create: опис — контакти замінюються на «…»", async () => {
  const d = db();
  await run(d, req("POST", CREATE, body({ description: "Під дубом. Дзвоніть +380671234567 або t.me/lisovyk" })));
  assertEquals(createArgs(d).p_description, "Під дубом. Дзвоніть … або …");
});

Deno.test("create: підказка ШІ зберігається лише з відомими полями; twin_alert → прапорець точки", async () => {
  const d = db();
  await run(
    d,
    req("POST", CREATE, body({
      species_id: "boletus_edulis",
      ai_check: {
        model_version: "bioclip2-int8-1",
        top: [{ species_id: "boletus_edulis", level: "high", probability: 0.93 }, { species_id: "tylopilus_felleus", level: "low" }],
        match: true,
        twin_alert: true,
        confidence: 0.87,
        exif: { verified: true }, // клієнт не може підробити серверну перевірку EXIF
      },
    })),
  );
  const p = createArgs(d);
  assertEquals(p.p_twin_alert, true);
  const { photo_sha256: _hash, ...ai } = p.p_ai_check as Record<string, unknown>;
  assertEquals(ai, {
    model_version: "bioclip2-int8-1",
    subject: "mushroom", // старий застосунок поля не має: список видів є
    top: [{ species_id: "boletus_edulis", level: "high" }, { species_id: "tylopilus_felleus", level: "low" }],
    match: true,
    twin_alert: true,
    exif: { has_exif: false, verified: false, reason: null },
    location: { mocked: null },
  });
  // жодних числових ймовірностей
  assertEquals(/0\.93|0\.87|probability|confidence/.test(JSON.stringify(p)), false);
});

Deno.test("create: некоректна підказка ШІ (відсотки замість рівнів тощо) → 422", async () => {
  const ok = { model_version: "m1", top: [], match: false, twin_alert: false };
  for (
    const ai_check of [
      { ...ok, top: [{ species_id: "boletus_edulis", level: 0.93 }] },
      { ...ok, top: [{ species_id: "boletus_edulis", level: "93%" }] },
      { ...ok, top: [{ level: "high" }] },
      { ...ok, top: new Array(6).fill({ species_id: "boletus_edulis", level: "low" }) },
      { ...ok, top: "boletus_edulis" },
      { ...ok, model_version: "" },
      { ...ok, match: "yes" },
      { ...ok, twin_alert: undefined },
      "match",
      [ok],
    ]
  ) {
    const { res, json } = await run(db(), req("POST", CREATE, body({ ai_check })));
    assertEquals(res.status, 422, JSON.stringify(ai_check));
    assertEquals(json.error, "validation_error");
  }
});

Deno.test("create: валідація тіла → 422 validation_error з текстом українською", async () => {
  for (
    const bad of [
      body({ client_id: "123" }),
      body({ lat: 91 }),
      body({ lat: "50.45" }),
      body({ lng: -181 }),
      body({ lng: null }),
      body({ captured_at: "вчора" }),
      body({ captured_at: "10.11.2026 09:30" }),
      body({ captured_at: 1794303000 }),
      body({ captured_at: "2026-11-12T12:00:01Z" }), // більш ніж на добу в майбутньому
      body({ visibility: "friends" }),
      body({ visibility: undefined }),
      body({ species_id: 42 }),
      body({ species_id: "" }),
      body({ description: 42 }),
      body({ description: "я".repeat(501) }),
      [body()],
      null,
    ]
  ) {
    const d = db();
    const { res, json, calls } = await run(d, req("POST", CREATE, bad));
    assertEquals(res.status, 422, JSON.stringify(bad));
    assertEquals(json.error, "validation_error");
    assert(/[а-яіїє]/i.test(json.message), `message українською: ${json.message}`);
    assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
    assertEquals(calls.length, 0);
  }
});

Deno.test("create: не JSON → 400 invalid_json; без токена → 401", async () => {
  const raw = new Request(CREATE, {
    method: "POST",
    headers: { Authorization: "Bearer test-jwt", "Content-Type": "application/json" },
    body: "{not json",
  });
  const a = await run(db(), raw);
  assertEquals(a.res.status, 400);
  assertEquals(a.json.error, "invalid_json");

  const noToken = new Request(CREATE, { method: "POST", body: JSON.stringify(body()) });
  const b = await run(db(), noToken);
  assertEquals(b.res.status, 401);
});

Deno.test("create: час зйомки до доби в майбутньому (неточний годинник) приймається", async () => {
  const { res } = await run(db(), req("POST", CREATE, body({ captured_at: "2026-11-11T11:00:00+02:00" })));
  assertEquals(res.status, 201);
});

Deno.test("create: порядок перевірок — область → вид → ліміт → фото → вставка", async () => {
  const d = db();
  await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })));
  const order = d.calls.map((c) => c.key).filter((k) => !k.includes("rate_limit"));
  assertEquals(order, [
    "mushroom_picks.select", // ідемпотентність
    "users.select", // Home Region
    "rpc.point_in_region",
    "mushroom_catalog.select",
    "rpc.can_create_pick",
    "rpc.pick_neighbour_displays",
    "rpc.create_pick_guarded",
  ]);
});

Deno.test("pickPresentation: підписи й кольори для всіх станів", () => {
  assertEquals(pickPresentation("private", "pending").status_label, "Приватна точка");
  assertEquals(pickPresentation("private", "verified").status_label, "Приватна точка");
  assertEquals(pickPresentation("public", "pending"), { status_label: "Перевіряється", marker_color: "#9e9e9e" });
  assertEquals(pickPresentation("public", "conditional").status_label, "Перевіряється");
  assertEquals(pickPresentation("public", "verified"), { status_label: "Підтверджено", marker_color: "#43a047" });
  assertEquals(pickPresentation("public", "rejected").status_label, "Відхилено");
  assertEquals(pickPresentation("public", "???").status_label, "Перевіряється");
});

// ─── B3.8: відповідь знахідкою на чужу публічну точку (ADR-019 §19.5) ──────

const TARGET = "33333333-3333-4333-8333-333333333333";
const replyBody = (o: Record<string, unknown> = {}) =>
  body({ visibility: "public", species_id: "boletus_edulis", reply_to: TARGET, ...o });

Deno.test("v1-picks POST reply_to: перевірка до створення, підтвердження — після; відповідь сервера словами", async () => {
  const d = db({
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.confirm_pick": { data: { ok: true, counted: true, reason: null, confirmations: 1, verified: true }, error: null },
  });
  const { res, json } = await run(d, req("POST", CREATE, replyBody()));
  assertEquals(res.status, 201);
  assertEquals(json.data.confirmation, { counted: true, label: "Дякуємо! Ви підтвердили точку своєю знахідкою" });
  assertEquals(find(d, "rpc.can_confirm_pick")?.args[0], { p_user_id: USER, p_target_id: TARGET, p_species_id: "boletus_edulis" });
  assertEquals(find(d, "rpc.confirm_pick")?.args[0], { p_user_id: USER, p_target_id: TARGET, p_reply_pick_id: PICK_ID });
  const order = d.calls.map((c) => c.key);
  assert(order.indexOf("rpc.can_confirm_pick") < order.indexOf("rpc.create_pick_guarded"));
  assert(order.indexOf("rpc.create_pick_guarded") < order.indexOf("rpc.confirm_pick"));
});

Deno.test("v1-picks POST reply_to: не зараховано — точка створена, причина без відстаней і координат", async () => {
  const d = db({
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.confirm_pick": { data: { ok: true, counted: false, reason: "too_far", confirmations: 0, verified: false }, error: null },
  });
  const { res, json } = await run(d, req("POST", CREATE, replyBody()));
  assertEquals(res.status, 201);
  assertEquals(json.data.confirmation.counted, false);
  assert(String(json.data.confirmation.label).includes("200 м"));
  assert(!JSON.stringify(json).includes(String(KYIV.lat)));
});

Deno.test("v1-picks POST reply_to: відмова до створення — свою / інший вид / вичерпано; файл і ліміт не чіпаємо", async () => {
  for (const [code, status] of [["own_pick", 422], ["species_mismatch", 422], ["attempts_exhausted", 409], ["pick_not_found", 404]] as const) {
    const d = db({ "rpc.can_confirm_pick": { data: { allowed: false, code, message: "текст сервера" }, error: null } });
    const { res, json, calls } = await run(d, req("POST", CREATE, replyBody()));
    assertEquals(res.status, status, code);
    assertEquals(json.error, code);
    assertEquals(json.message, "текст сервера");
    assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
    assertEquals(calls.filter((c) => c.op === "upload").length, 0);
  }
});

Deno.test("v1-picks POST reply_to: лише публічна відповідь, id — UUID; гість — 403", async () => {
  const priv = await run(db(), req("POST", CREATE, replyBody({ visibility: "private" })));
  assertEquals(priv.res.status, 422);
  const bad = await run(db(), req("POST", CREATE, replyBody({ reply_to: "not-a-uuid" })));
  assertEquals(bad.res.status, 422);
  const guest = await run(db(), req("POST", CREATE, replyBody()), { isAnonymous: true });
  assertEquals(guest.res.status, 403);
});

Deno.test("v1-picks POST reply_to: збій зарахування не губить створену точку", async () => {
  const d = db({
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.confirm_pick": { data: null, error: { message: "boom" } },
  });
  const { res, json } = await run(d, req("POST", CREATE, replyBody()));
  assertEquals(res.status, 201);
  assertEquals(json.data.id, PICK_ID);
  assertEquals(json.data.confirmation.counted, false);
});

Deno.test("v1-picks POST location_mocked (B3.8b): зберігається з точкою; не true/false — 422", async () => {
  for (const [value, stored] of [[false, false], [true, true], [undefined, null]] as const) {
    const d = db();
    const { res } = await run(d, req("POST", CREATE, body(value === undefined ? {} : { location_mocked: value })));
    assertEquals(res.status, 201, String(value));
    assertEquals((createArgs(d).p_ai_check as { location: unknown }).location, { mocked: stored });
  }
  const bad = await run(db(), req("POST", CREATE, body({ location_mocked: "yes" })));
  assertEquals(bad.res.status, 422);
});

Deno.test("v1-picks POST reply_to: підмінене місце — точку створено, підтвердження немає, пояснення словами", async () => {
  const d = db({
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.confirm_pick": { data: { ok: true, counted: false, reason: "mock_location" }, error: null },
  });
  const { res, json } = await run(d, req("POST", CREATE, replyBody({ location_mocked: true })));
  assertEquals(res.status, 201);
  assertEquals(json.data.confirmation.counted, false);
  assert(String(json.data.confirmation.label).includes("підмінене"));
});

// ─── Перевірка фото на телефоні перед публікацією (ADR-018 §18.4) ──────────

Deno.test("create public: фото не перевірено — точка приватна з поясненням; «не гриб» — 422", async () => {
  for (const ai of [null, { ...AI_OK, subject: undefined, top: [] }]) {
    const d = db();
    const { res, json } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", ai_check: ai })));
    assertEquals([res.status, json.data.visibility], [201, "private"]);
    assert(String(json.data.notice_label).includes("приватною"));
    const p = createArgs(d);
    assertEquals([p.p_visibility, p.p_display_lat], ["private", null]);
    assertEquals((d.calls.find((c) => c.key === "rpc.can_create_pick")!.args[0] as Record<string, unknown>).p_visibility, "private");
  }
  const no = { ...AI_OK, subject: "not_mushroom", top: [], match: false };
  const d = db();
  const { res, json, calls } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", ai_check: no })));
  assertEquals([res.status, json.error, calls.length], [422, "photo_not_mushroom", 0]);
  // приватно зберегти можна, результат перевірки записано
  const mine = db();
  assertEquals((await run(mine, req("POST", CREATE, body({ species_id: "boletus_edulis", ai_check: no })))).res.status, 201);
  assertEquals((createArgs(mine).p_ai_check as Record<string, unknown>).subject, "not_mushroom");
});

Deno.test("create public: ШІ не впевнений — публікується; відповідь знахідкою без перевірки — 422", async () => {
  const unclear = { ...AI_OK, subject: "unclear", top: [], match: false };
  const { res, json } = await run(db(), req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", ai_check: unclear })));
  assertEquals([res.status, json.data.visibility, json.data.notice_label], [201, "public", undefined]);
  const d = db({ "rpc.can_confirm_pick": { data: { allowed: true }, error: null } });
  const reply = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis", ai_check: null, reply_to: OTHER })));
  assertEquals([reply.res.status, reply.json.error], [422, "photo_check_required"]);
  assertEquals(d.calls.some((c) => c.key === "rpc.create_pick_guarded"), false);
});


Deno.test("private photo: thumbnail only, original stays a draft until commit", async () => {
  const original = jpegWithExif({ ...KYIV, dateTimeOriginal: "2026:11:10 09:30:00" });
  const preview = buildJpeg();
  const d = db();
  let encoded = false;
  const { res, store } = await run(d, req("POST", CREATE, body()), {
    files: { [DRAFT]: original },
    thumbnail: (bytes, format) => {
      encoded = true;
      assertEquals(format, "jpeg");
      assert(!includesAscii(bytes, "GPS"));
      return Promise.resolve(preview);
    },
  });
  assertEquals(res.status, 201);
  assert(encoded);
  assertEquals(store.get(FINAL), preview);
  assertEquals(store.has(DRAFT), false);
  assertEquals(createArgs(d).p_photo_path, FINAL);
  assertEquals((createArgs(d).p_ai_check as Record<string, unknown>).exif,
    { has_exif: true, verified: true, reason: null });
});

Deno.test("private photo: encoder failure or oversized output never saves original", async () => {
  const oversized = concat(buildJpeg(), new Uint8Array(30 * 1024));
  for (const thumbnail of [
    () => Promise.reject(new Error("encoder failed")),
    () => Promise.resolve(oversized),
    () => Promise.resolve(buildPng()),
  ]) {
    const d = db();
    const { res, store, calls } = await run(d, req("POST", CREATE, body()), { thumbnail });
    assertEquals(res.status, 422);
    assertEquals(find(d, "rpc.create_pick_guarded"), undefined);
    assertEquals(calls.some(c => c.op === "upload"), false);
    assertEquals(store.has(FINAL), false);
    assert(store.has(DRAFT));
  }
});

Deno.test("public photo: existing full resolution transport unchanged", async () => {
  const d = db();
  const original = buildJpeg();
  const { res, store } = await run(d, req("POST", CREATE, body({ visibility: "public", species_id: "boletus_edulis" })), {
    files: { [DRAFT]: original },
    thumbnail: () => Promise.reject(new Error("public photo must not enter private encoder")),
  });
  assertEquals(res.status, 201);
  assertEquals(store.get(`picks/${PICK_ID}.jpg`), original);
  assertEquals(store.has(FINAL), false);
});


Deno.test("old APK without local-retention capability keeps full photo and existing path", async () => {
  const d = db();
  const { res, store } = await run(d, req("POST", CREATE, body({ retain_local_photo: undefined })), {
    thumbnail: () => Promise.reject(new Error("legacy must not lose its only original")),
  });
  assertEquals(res.status, 201);
  assert(store.has(`picks/${PICK_ID}.jpg`));
  assertEquals(store.has(FINAL), false);
  assertEquals((await run(db(), req("POST", CREATE, body({ retain_local_photo: "true" })))).res.status, 422);
});

Deno.test("upload-url: storage error details remain private, public error unchanged", async () => {
  const s = mockStorage();
  const marker = "synthetic-private-storage-detail";
  s.storage.createSignedUploadUrl = () => Promise.resolve({ data: null, error: { message: marker, path: marker, status: 503 } });
  const calls: unknown[][] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => calls.push(args);
  try {
    const { res, json } = await run(db(), req("POST", UPLOAD, uploadBody()), { storage: s });
    assertEquals(res.status, 500);
    assertEquals(json.error, "storage_error");
  } finally {
    console.error = original;
  }
  assertEquals(calls.length, 1);
  assertEquals(Deno.inspect(calls).includes(marker), false);
});

Deno.test("create: success diagnostic has no individual pick identifier", async () => {
  const calls: unknown[][] = [];
  const original = console.log;
  console.log = (...args: unknown[]) => calls.push(args);
  try {
    const { res } = await run(db(), req("POST", CREATE, body()));
    assertEquals(res.status, 201);
  } finally {
    console.log = original;
  }
  assert(calls.length > 0);
  assertEquals(Deno.inspect(calls).includes(PICK_ID), false);
});
