// B3.4: PATCH / DELETE v1-picks/{id} — зміна й видалення своєї точки.
import { assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import { handlePicks, type PicksStorage, validateUpdateBody } from "../../functions/_shared/v1/picks.ts";
import { fuzzPoint, fuzzSeed } from "../../functions/_shared/picks/fuzz.ts";
import { mockDb, req, type Results, RL_OK, verifyAs } from "./mock-db.ts";

const USER = "11111111-1111-4111-8111-111111111111";
const PICK = "99999999-9999-4999-8999-999999999999";
const URL_ = `http://localhost/v1-picks/${PICK}`;
const EXACT = { lat: 50.4501, lng: 30.5234 };

const never = () => Promise.reject(new Error("storage не використовується"));
const storage: PicksStorage = { createSignedUploadUrl: never, download: never, upload: never, remove: never, createSignedUrl: never };

function db(extra: Results = {}) {
  return mockDb({
    ...RL_OK,
    "users.select": { data: { home_region_id: 10 }, error: null },
    "rpc.get_pick_card_guarded": { data: { is_mine: true, lat: EXACT.lat, lng: EXACT.lng }, error: null },
    "rpc.update_pick_guarded": {
      data: { ok: true, pick: { id: PICK, pick_type: "public", verification_status: "pending", description: "біля струмка" } },
      error: null,
    },
    "rpc.delete_pick": { data: true, error: null },
    "rpc.pick_neighbour_displays": { data: [], error: null },
    ...extra,
  });
}

async function run(d: ReturnType<typeof mockDb>, r: Request, isAnonymous = false) {
  const res = await handle((x) => handlePicks(x, { db: d, storage, verify: verifyAs(USER, isAnonymous), fuzzSecret: "s" }))(r);
  return { res, json: await res.json() };
}
const args = (d: ReturnType<typeof mockDb>, key: string) => d.calls.find((c) => c.key === key)?.args[0] as Record<string, unknown>;

Deno.test("PATCH: публікація — зсунуте місце рахує сервер із точних координат; опис очищено від контактів", async () => {
  const d = db();
  const { res, json } = await run(d, req("PATCH", URL_, { visibility: "public", description: "біля струмка, тел. 0671234567" }));
  assertEquals(res.status, 200);
  assertEquals(json.data.visibility, "public");
  assertEquals(json.data.description, "біля струмка");
  const a = args(d, "rpc.update_pick_guarded");
  const fuzzed = await fuzzPoint(fuzzSeed(USER, EXACT.lat, EXACT.lng), EXACT.lat, EXACT.lng, "s");
  assertEquals([a.p_display_lat, a.p_display_lng], [fuzzed.lat, fuzzed.lng]);
  assertEquals(a.p_visibility, "public");
  assertEquals(a.p_set_description, true);
  assertEquals(String(a.p_description).includes("0671234567"), false);
});

Deno.test("PATCH: публікація знову — те саме показане місце; контур лісу з телефону враховано", async () => {
  const shown = { lat: 50.4531, lng: 30.5211 };
  const again = db({ "rpc.pick_neighbour_displays": { data: [{ ...shown, label_lat: 1, label_lng: 1, shift_m: 380, own: true }], error: null } });
  await run(again, req("PATCH", URL_, { visibility: "public" }));
  assertEquals(args(again, "rpc.pick_neighbour_displays"), { p_user_id: USER, p_lat: EXACT.lat, p_lng: EXACT.lng, p_pick_id: PICK });
  assertEquals([args(again, "rpc.update_pick_guarded").p_display_lat, args(again, "rpc.update_pick_guarded").p_display_lng], [shown.lat, shown.lng]);

  const { lat, lng } = EXACT;
  const forest_contour = [[[lng - 0.0005, lat - 0.0005], [lng + 0.009, lat - 0.0005], [lng + 0.009, lat + 0.0005], [lng - 0.0005, lat + 0.0005]]];
  const d = db();
  assertEquals((await run(d, req("PATCH", URL_, { visibility: "public", forest_contour }))).res.status, 200);
  const a = args(d, "rpc.update_pick_guarded");
  assertEquals((a.p_display_lng as number) > lng + 0.003 && Math.abs((a.p_display_lat as number) - lat) <= 0.0005, true);
});

Deno.test("PATCH: поки рахували, поруч з'явилася інша своя точка, — місце рахуємо знову", async () => {
  const neighbour = { lat: 50.4531, lng: 30.5211, label_lat: 50.4531, label_lng: 30.5211, shift_m: 400, own: false };
  let asked = 0, written = 0;
  const d = db({
    "rpc.pick_neighbour_displays": () => ({ data: asked++ === 0 ? [] : [neighbour], error: null }),
    "rpc.update_pick_guarded": () => written++ === 0
      ? { data: { ok: false, code: "shift_changed" }, error: null }
      : { data: { ok: true, pick: { id: PICK, pick_type: "public", verification_status: "pending", description: null } }, error: null },
  });
  assertEquals((await run(d, req("PATCH", URL_, { visibility: "public" }))).res.status, 200);
  const tries = d.calls.filter((c) => c.key === "rpc.update_pick_guarded").map((c) => c.args[0] as Record<string, unknown>);
  assertEquals(tries.length, 2);
  assertEquals([tries[1].p_display_lat, tries[1].p_display_lng], [neighbour.lat, neighbour.lng]);
  assertEquals(tries[1].p_shift_seen, { lat: EXACT.lat, lng: EXACT.lng, pick_id: PICK, known: [neighbour] });
});

Deno.test("PATCH: зсуви поруч змінюються щоразу — 503 «спробуйте ще раз», не безкінечно", async () => {
  const d = db({ "rpc.update_pick_guarded": { data: { ok: false, code: "shift_changed" }, error: null } });
  const { res, json } = await run(d, req("PATCH", URL_, { visibility: "public" }));
  assertEquals([res.status, json.error, /Спробуйте ще раз/.test(json.message)], [503, "try_again", true]);
  assertEquals(d.calls.filter((c) => c.key === "rpc.update_pick_guarded").length, 5);
});

Deno.test("PATCH: лише опис — без зсуву й без запиту картки; null прибирає опис", async () => {
  const d = db({ "rpc.update_pick_guarded": { data: { ok: true, pick: { id: PICK, pick_type: "private", verification_status: "pending", description: null } }, error: null } });
  const { res, json } = await run(d, req("PATCH", URL_, { description: null }));
  assertEquals(res.status, 200);
  assertEquals(json.data.description, null);
  assertEquals(d.calls.some((c) => c.key === "rpc.get_pick_card_guarded"), false);
  const a = args(d, "rpc.update_pick_guarded");
  assertEquals([a.p_visibility, a.p_set_description, a.p_description, a.p_display_lat], [null, true, null, null]);
});

Deno.test("PATCH: чужа точка (картка не моя) — 404 без зміни", async () => {
  const d = db({ "rpc.get_pick_card_guarded": { data: { is_mine: false, lat: 1, lng: 2 }, error: null } });
  const { res, json } = await run(d, req("PATCH", URL_, { visibility: "public" }));
  assertEquals(res.status, 404);
  assertEquals(json.error, "pick_not_found");
  assertEquals(d.calls.some((c) => c.key === "rpc.update_pick_guarded"), false);
});

Deno.test("PATCH: відмови БД — коди й статуси (вид, рівень, ліміти, не знайдено)", async () => {
  for (const [code, status] of [["species_required", 422], ["level_required", 403], ["weekly_limit_reached", 429], ["private_limit_reached", 429], ["pick_not_found", 404]] as const) {
    const d = db({ "rpc.update_pick_guarded": { data: { ok: false, code, message: "текст сервера" }, error: null } });
    const { res, json } = await run(d, req("PATCH", URL_, { visibility: "private" }));
    assertEquals([res.status, json.error], [status, code], code);
  }
});

Deno.test("PATCH: гість не публікує; фото й вид не змінюються; порожнє тіло — 422", async () => {
  assertEquals((await run(db(), req("PATCH", URL_, { visibility: "public" }), true)).res.status, 403);
  for (const body of [{ species_id: "boletus_edulis" }, { photo: "x" }, {}, { visibility: "friends" }]) {
    const d = db();
    const { res } = await run(d, req("PATCH", URL_, body));
    assertEquals(res.status, 422, JSON.stringify(body));
    assertEquals(d.calls.some((c) => c.key === "rpc.update_pick_guarded"), false);
  }
  // гість може змінити опис своєї приватної точки
  assertEquals((await run(db(), req("PATCH", URL_, { description: "ок" }), true)).res.status, 200);
});

Deno.test("DELETE: своя — 200; чужа, видалена чи неіснуюча — 404", async () => {
  const d = db();
  const { res, json } = await run(d, req("DELETE", URL_));
  assertEquals([res.status, json.data.deleted], [200, true]);
  assertEquals(args(d, "rpc.delete_pick"), { p_user_id: USER, p_pick_id: PICK });
  const miss = await run(db({ "rpc.delete_pick": { data: false, error: null } }), req("DELETE", URL_));
  assertEquals([miss.res.status, miss.json.error], [404, "pick_not_found"]);
});

Deno.test("validateUpdateBody: visibility, description і перевірка фото разом із публікацією", () => {
  assertEquals(validateUpdateBody({ visibility: "private" }), { visibility: "private", description: undefined, aiCheck: null, forestContour: undefined });
  assertEquals(validateUpdateBody({ description: "  " }).description, null);
});

const AI = { model_version: "t", subject: "unclear", top: [], match: false, twin_alert: false };

Deno.test("PATCH: перевірка фото з телефону передається лише разом із публікацією", async () => {
  const d = db();
  assertEquals((await run(d, req("PATCH", URL_, { visibility: "public", ai_check: AI }))).res.status, 200);
  assertEquals(args(d, "rpc.update_pick_guarded").p_ai_check, AI);
  for (const body of [{ visibility: "private", ai_check: AI }, { description: "x", ai_check: AI }, { visibility: "public", ai_check: { ...AI, subject: "mushroom" } }]) {
    assertEquals((await run(db(), req("PATCH", URL_, body))).res.status, 422);
  }
});

Deno.test("PATCH: фото не перевірено або «не гриб» — 422 словами сервера", async () => {
  for (const code of ["photo_check_required", "photo_not_mushroom"]) {
    const { res, json } = await run(db({ "rpc.update_pick_guarded": { data: { ok: false, code, message: "текст" }, error: null } }), req("PATCH", URL_, { visibility: "public" }));
    assertEquals([res.status, json.error], [422, code]);
  }
});

const REPORT = `${URL_}/photo-report`;

Deno.test("POST photo-report: причина зі списку; відповідь словами", async () => {
  for (const [hidden, label] of [[false, "Дякуємо! Скаргу на фото враховано"], [true, "Дякуємо! Фото приховано"]] as const) {
    const d = db({ "rpc.report_pick_photo_guarded": { data: { ok: true, hidden }, error: null } });
    const { res, json } = await run(d, req("POST", REPORT, { reason: "not_mushroom" }));
    assertEquals([res.status, json.data], [200, { photo_hidden: hidden, label }]);
    assertEquals(args(d, "rpc.report_pick_photo_guarded"), { p_user_id: USER, p_region_id: 10, p_pick_id: PICK, p_reason: "not_mushroom" });
  }
});

Deno.test("POST photo-report: гість, інша причина, метод, відмови БД", async () => {
  const reached = (d: ReturnType<typeof mockDb>) => d.calls.some((c) => c.key === "rpc.report_pick_photo_guarded");
  const guest = db();
  assertEquals((await run(guest, req("POST", REPORT, { reason: "person" }), true)).res.status, 403);
  assertEquals(reached(guest), false);
  for (const body of [{}, { reason: "wrong_species" }, { reason: 1 }]) {
    const d = db();
    assertEquals((await run(d, req("POST", REPORT, body))).res.status, 422);
    assertEquals(reached(d), false);
  }
  assertEquals((await run(db(), req("GET", REPORT))).res.status, 405);
  for (const [code, status] of [["pick_not_found", 404], ["own_pick", 422], ["report_limit_reached", 429]] as const) {
    const d = db({ "rpc.report_pick_photo_guarded": { data: { ok: false, code, message: "текст" }, error: null } });
    const { res, json } = await run(d, req("POST", REPORT, { reason: "offensive" }));
    assertEquals([res.status, json.error], [status, code]);
  }
});

Deno.test("POST deleted: лише власні видалені точки; збій бази — помилка, а не порожня чи повна відповідь", async () => {
  const live = "22222222-2222-4222-8222-222222222222";
  const URL_D = "http://localhost/v1-picks/deleted";
  const d = db({ "mushroom_picks.select": { data: [{ id: PICK, deleted_at: "2026-12-30T10:00:00Z" }, { id: live, deleted_at: null }], error: null } });
  const { res, json } = await run(d, req("POST", URL_D, { ids: [PICK, live] }));
  assertEquals([res.status, json.data], [200, { deleted: [PICK] }]);
  assertEquals(d.calls.find((c) => c.key === "mushroom_picks.select")?.filters, [["user_id", USER], ["id", [PICK, live]]]);

  assertEquals((await run(db({ "mushroom_picks.select": { data: null, error: { message: "x" } } }), req("POST", URL_D, { ids: [PICK] }))).res.status, 500);
  for (const ids of [undefined, [], "x", ["not-an-id"], [1], Array(101).fill(PICK)]) {
    assertEquals((await run(db(), req("POST", URL_D, { ids }))).res.status, 422);
  }
});
