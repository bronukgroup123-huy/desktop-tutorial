import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import { handlePicks, type PicksStorage } from "../../functions/_shared/v1/picks.ts";
import { dateLabel, MAP_LIMIT, parsePicksMapQuery } from "../../functions/_shared/v1/picks-map.ts";
import { type Call, mockDb, req, type Results, RL_BLOCKED, RL_OK, verifyAs } from "./mock-db.ts";

const USER = "11111111-1111-4111-8111-111111111111";
const PICK = "99999999-9999-4999-8999-999999999999";
const MAP = "http://localhost/v1-picks/map";
const CARD = `http://localhost/v1-picks/${PICK}`;
// Справжнє місце чужої точки — його не має бути в жодній відповіді.
const EXACT = { lat: 50.4501, lng: 30.5234 };
const SHOWN = { lat: 50.4537, lng: 30.5234 };

const foreign = (o: Record<string, unknown> = {}) => ({
  id: PICK,
  lat: SHOWN.lat,
  lng: SHOWN.lng,
  is_exact: false,
  is_mine: false,
  pick_type: "public",
  verification_status: "pending",
  species_id: "boletus_edulis",
  name_ua: "Білий гриб",
  ...o,
});
const own = (o: Record<string, unknown> = {}) =>
  foreign({ lat: EXACT.lat, lng: EXACT.lng, is_exact: true, is_mine: true, ...o });

function db(extra: Results = {}) {
  return mockDb({
    ...RL_OK,
    "users.select": { data: { home_region_id: 10 }, error: null },
    "rpc.get_picks_map_guarded": { data: [], error: null },
    "rpc.get_pick_card_guarded": { data: null, error: null },
    ...extra,
  });
}

function storage(fail = false) {
  const signed: Array<[string, number]> = [];
  const never = () => Promise.reject(new Error("not used by map endpoints"));
  const s: PicksStorage = {
    createSignedUploadUrl: never,
    download: never,
    upload: never,
    remove: never,
    createSignedUrl(path, expiresIn) {
      signed.push([path, expiresIn]);
      return Promise.resolve(
        fail
          ? { data: null, error: { message: "boom" } }
          : { data: { signedUrl: `https://proj.supabase.co/signed/${path}?token=t` }, error: null },
      );
    },
  };
  return { s, signed };
}

async function run(d: ReturnType<typeof mockDb>, r: Request, st = storage(), isAnonymous = false) {
  const res = await handle((x) =>
    handlePicks(x, { db: d, storage: st.s, verify: verifyAs(USER, isAnonymous), fuzzSecret: "s" })
  )(r);
  return { res, json: await res.json(), signed: st.signed };
}

const find = (d: ReturnType<typeof mockDb>, key: string): Call | undefined => d.calls.find((c) => c.key === key);

// ─── Карта ──────────────────────────────────────────────────────────────────

Deno.test("map: 200 — точки з готовими підписами й кольорами; уся область, без приватних", async () => {
  const d = db({
    "rpc.get_picks_map_guarded": {
      data: [
        foreign(),
        foreign({ id: "22222222-2222-4222-8222-222222222222", verification_status: "verified" }),
        own({ id: "33333333-3333-4333-8333-333333333333" }),
      ],
      error: null,
    },
  });
  const { res, json } = await run(d, req("GET", MAP));
  assertEquals(res.status, 200);
  assertEquals(json.data.truncated, false);
  assertEquals(json.data.points, [
    {
      id: PICK, lat: SHOWN.lat, lng: SHOWN.lng, is_exact: false, is_mine: false, visibility: "public",
      species_id: "boletus_edulis", name_label: "Білий гриб", status_label: "Перевіряється", marker_color: "#9e9e9e",
      shared_from_label: null, marker_item: null,
    },
    {
      id: "22222222-2222-4222-8222-222222222222", lat: SHOWN.lat, lng: SHOWN.lng, is_exact: false, is_mine: false,
      visibility: "public", species_id: "boletus_edulis", name_label: "Білий гриб", status_label: "Підтверджено",
      marker_color: "#43a047", shared_from_label: null, marker_item: null,
    },
    {
      id: "33333333-3333-4333-8333-333333333333", lat: EXACT.lat, lng: EXACT.lng, is_exact: true, is_mine: true,
      visibility: "public", species_id: "boletus_edulis", name_label: "Білий гриб", status_label: "Перевіряється",
      marker_color: "#9e9e9e", shared_from_label: null, marker_item: null,
    },
  ]);
  assertEquals(find(d, "rpc.get_picks_map_guarded")!.args[0], {
    p_user_id: USER, p_region_id: 10,
    p_min_lng: null, p_min_lat: null, p_max_lng: null, p_max_lat: null,
    p_include_private: false, p_limit: MAP_LIMIT,
  });
});

Deno.test("map: для чужих точок у відповіді немає полів, яких не дав сервер БД (жодного geom)", async () => {
  const d = db({ "rpc.get_picks_map_guarded": { data: [foreign({ geom: "0101...", user_id: "author", exact_lat: EXACT.lat })], error: null } });
  const { json } = await run(d, req("GET", MAP));
  const text = JSON.stringify(json);
  assertEquals(text.includes(String(EXACT.lat)), false);
  assertEquals(/geom|user_id|author/.test(text), false);
  // чужа точка ніколи не позначається як точна, навіть якщо БД помилково так скаже
  const forged = db({ "rpc.get_picks_map_guarded": { data: [foreign({ is_exact: true })], error: null } });
  assertEquals((await run(forged, req("GET", MAP))).json.data.points[0].is_exact, false);
});

Deno.test("map: значок автора (B9.6) — лише на приватній точці, своїй або поширеній мені", async () => {
  const d = db({
    "rpc.get_picks_map_guarded": {
      data: [
        own({ id: "a1", pick_type: "private", marker_item: "marker_red" }),
        // публічна своя — стандартна, навіть якщо БД помилково дала значок
        own({ id: "a2", marker_item: "marker_red" }),
        foreign({ id: "a3", pick_type: "private", is_exact: true, shared_from: "Олена", marker_item: "marker_gold" }),
        // чужа публічна — стандартна
        foreign({ id: "a4", marker_item: "marker_blue" }),
        // неочікуваний id — стандартна
        own({ id: "a5", pick_type: "private", marker_item: "bg_autumn" }),
        own({ id: "a6", pick_type: "private" }),
      ],
      error: null,
    },
  });
  const { json } = await run(d, req("GET", `${MAP}?mine=true`));
  assertEquals(
    (json.data.points as { marker_item: string | null }[]).map((p) => p.marker_item),
    ["marker_red", null, "marker_gold", null, null, null],
  );
});

Deno.test("map: bbox і mine=true передаються в БД; приватна точка — «Приватна точка»", async () => {
  const d = db({
    "rpc.get_picks_map_guarded": {
      data: [own({ pick_type: "private", species_id: null, name_ua: null })],
      error: null,
    },
  });
  const { json } = await run(d, req("GET", `${MAP}?bbox=30.2,50.2,30.9,50.7&mine=true`));
  const p = find(d, "rpc.get_picks_map_guarded")!.args[0] as Record<string, unknown>;
  assertEquals([p.p_min_lng, p.p_min_lat, p.p_max_lng, p.p_max_lat], [30.2, 50.2, 30.9, 50.7]);
  assertEquals(p.p_include_private, true);
  assertEquals(json.data.points[0].status_label, "Приватна точка");
  assertEquals(json.data.points[0].name_label, "Не знаю, що це");
  assertEquals(json.data.points[0].species_id, null);
});

Deno.test("map: більше точок, ніж ліміт → truncated", async () => {
  const many = Array.from({ length: MAP_LIMIT + 1 }, (_, i) => foreign({ id: `pick-${i}` }));
  const { json } = await run(db({ "rpc.get_picks_map_guarded": { data: many, error: null } }), req("GET", MAP));
  assertEquals(json.data.points.length, MAP_LIMIT);
  assertEquals(json.data.truncated, true);
});

Deno.test("map: некоректний / завеликий bbox і mine → 400", async () => {
  for (
    const [query, code] of [
      ["bbox=1,2,3", "invalid_bbox"],
      ["bbox=a,b,c,d", "invalid_bbox"],
      ["bbox=31,50,30,51", "invalid_bbox"],
      ["bbox=30,50,31,95", "invalid_bbox"],
      ["bbox=20,44,41,53", "bbox_too_large"],
      ["mine=yes", "invalid_mine"],
    ]
  ) {
    const d = db();
    const { res, json } = await run(d, req("GET", `${MAP}?${query}`));
    assertEquals(res.status, 400, query);
    assertEquals(json.error, code);
    assertEquals(find(d, "rpc.get_picks_map_guarded"), undefined);
  }
  assertEquals(parsePicksMapQuery(new URL(`${MAP}?mine=0`)), { bbox: null, mine: false });
  assertEquals(parsePicksMapQuery(new URL(`${MAP}?mine=1`)).mine, true);
});

Deno.test("map: 401 без токена, 409 без області, 429, гість — можна", async () => {
  const noToken = await run(db(), new Request(MAP));
  assertEquals(noToken.res.status, 401);

  const noRegion = await run(db({ "users.select": { data: { home_region_id: null }, error: null } }), req("GET", MAP));
  assertEquals(noRegion.res.status, 409);
  assertEquals(noRegion.json.error, "home_region_required");

  assertEquals((await run(db(RL_BLOCKED), req("GET", MAP))).res.status, 429);
  assertEquals((await run(db(), req("GET", MAP), storage(), true)).res.status, 200);
});

Deno.test("map: помилка БД → 500 без деталей", async () => {
  const { res, json } = await run(db({ "rpc.get_picks_map_guarded": { data: null, error: { message: "secret sql" } } }), req("GET", MAP));
  assertEquals(res.status, 500);
  assertEquals(json.error, "db_error");
  assertEquals(JSON.stringify(json).includes("secret"), false);
});

// ─── Картка ─────────────────────────────────────────────────────────────────

Deno.test("card: чужа публічна — фото, назва, опис, дата, статус, застереження; без автора і точного часу", async () => {
  const d = db({
    "rpc.get_pick_card_guarded": {
      data: { ...foreign(), description: "Під сосною", photo_path: `picks/${PICK}.jpg`, taken_at: "2026-11-10T09:30:00Z" },
      error: null,
    },
  });
  const { res, json, signed } = await run(d, req("GET", CARD));
  assertEquals(res.status, 200);
  assertEquals(json.data, {
    id: PICK, lat: SHOWN.lat, lng: SHOWN.lng, is_exact: false, is_mine: false, visibility: "public",
    species_id: "boletus_edulis", name_label: "Білий гриб", status_label: "Перевіряється", marker_color: "#9e9e9e",
    shared_from_label: null,
    description: "Під сосною",
    confirmed_label: null,
    confirmed_by_me: false,
    twin_warning_label: null,
    date_label: "10 листопада 2026 р.",
    captured_at: null,
    photo_url: `https://proj.supabase.co/signed/picks/${PICK}.jpg?token=t`,
    photo_thumbnail_only: false,
    disclaimer_label: "Фото користувача — не порада їсти гриб",
    photo_hidden_label: null,
    photo_reported_label: null,
    photo_report_reasons: [
      { id: "not_mushroom", label: "На фото не гриб" },
      { id: "not_own", label: "Чуже фото або знімок екрана" },
      { id: "person", label: "На фото людина або особисті дані" },
      { id: "offensive", label: "Образливе або непристойне" },
    ],
    species_check_label: null,
    photo_check_needed: false,
    actions: ["report_photo"],
  });
  assertEquals(signed, [[`picks/${PICK}.jpg`, 600]]);
  assertEquals(find(d, "rpc.get_pick_card_guarded")!.args[0], { p_user_id: USER, p_region_id: 10, p_pick_id: PICK });
  assertEquals(/photo_path|user_id|09:30/.test(JSON.stringify(json)), false);
});

Deno.test("card: своя приватна — точні координати й час зйомки, без застереження", async () => {
  const d = db({
    "rpc.get_pick_card_guarded": {
      data: {
        ...own({ pick_type: "private", species_id: null, name_ua: null }),
        description: null, photo_path: `picks/${PICK}.jpg`, taken_at: "2026-11-10T22:30:00Z",
      },
      error: null,
    },
  });
  const { res, json } = await run(d, req("GET", CARD));
  assertEquals(res.headers.get("Cache-Control"), "private, no-store");
  assertEquals([json.data.lat, json.data.lng, json.data.is_exact], [EXACT.lat, EXACT.lng, true]);
  assertEquals(json.data.captured_at, "2026-11-10T22:30:00Z");
  assertEquals(json.data.date_label, "11 листопада 2026 р."); // київський час — уже наступна доба
  assertEquals(json.data.status_label, "Приватна точка");
  assertEquals(json.data.disclaimer_label, null);
  assertEquals(json.data.name_label, "Не знаю, що це");
});

Deno.test("card: точки немає або її не можна бачити → 404 pick_not_found", async () => {
  const { res, json, signed } = await run(db(), req("GET", CARD));
  assertEquals(res.status, 404);
  assertEquals(json.error, "pick_not_found");
  assertEquals(signed.length, 0);
});

Deno.test("card: фото без шляху або збій підпису → photo_url: null, картка все одно відкривається", async () => {
  const row = { ...foreign(), description: null, photo_path: null, taken_at: "2026-11-10T09:30:00Z" };
  const noPhoto = await run(db({ "rpc.get_pick_card_guarded": { data: row, error: null } }), req("GET", CARD));
  assertEquals(noPhoto.json.data.photo_url, null);
  assertEquals(noPhoto.signed.length, 0);

  const failed = await run(
    db({ "rpc.get_pick_card_guarded": { data: { ...row, photo_path: "picks/x.jpg" }, error: null } }),
    req("GET", CARD),
    storage(true),
  );
  assertEquals(failed.res.status, 200);
  assertEquals(failed.json.data.photo_url, null);
});

Deno.test("card: 401 без токена; 409 без області; некоректний id → 404 not_found", async () => {
  assertEquals((await run(db(), new Request(CARD))).res.status, 401);
  const noRegion = await run(db({ "users.select": { data: { home_region_id: null }, error: null } }), req("GET", CARD));
  assertEquals(noRegion.res.status, 409);
  const bad = await run(db(), req("GET", "http://localhost/v1-picks/not-a-uuid"));
  assertEquals(bad.res.status, 404);
  assertEquals(bad.json.error, "not_found");
});

Deno.test("species: список видів для вибору назви + «Не знаю, що це»; кешується на годину", async () => {
  const d = db({
    "mushroom_catalog.select": {
      data: [
        { id: "boletus_edulis", name_ua: "Білий гриб", name_lat: "Boletus edulis" },
        { id: "cantharellus_cibarius", name_ua: "Лисичка справжня", name_lat: null },
      ],
      error: null,
    },
  });
  const { res, json } = await run(d, req("GET", "http://localhost/v1-picks/species"));
  assertEquals(res.status, 200);
  assertEquals(json.data, {
    species: [
      { id: "boletus_edulis", name_label: "Білий гриб", latin_label: "Boletus edulis" },
      { id: "cantharellus_cibarius", name_label: "Лисичка справжня", latin_label: null },
    ],
    unknown_label: "Не знаю, що це",
  });
  assertEquals(res.headers.get("Cache-Control"), "private, max-age=3600");
  assertEquals(find(d, "mushroom_catalog.select")!.filters, [["order", "name_ua"]]);

  assertEquals((await run(db(), new Request("http://localhost/v1-picks/species"))).res.status, 401);
  assertEquals((await run(db(), req("POST", "http://localhost/v1-picks/species", {}))).res.status, 405);
});

Deno.test("dateLabel: дата українською за київським часом", () => {
  assertEquals(dateLabel("2026-11-10T09:30:00Z"), "10 листопада 2026 р.");
  assertEquals(dateLabel("2026-01-01T00:30:00+02:00"), "1 січня 2026 р.");
  assertEquals(dateLabel("нісенітниця"), null);
  assertEquals(dateLabel(null), null);
  assert(dateLabel("2026-06-15T12:00:00Z")!.includes("червня"));
});

Deno.test("confirmedLabel: відмінки й дата; без підтверджень — null", async () => {
  const { confirmedLabel } = await import("../../functions/_shared/v1/picks-map.ts");
  assertEquals(confirmedLabel(0, null), null);
  assertEquals(confirmedLabel(1, "2026-11-20T10:00:00Z"), "Підтвердив 1 грибник, останнє — 20 листопада 2026 р.");
  assertEquals(confirmedLabel(3, null), "Підтвердили 3 грибники");
  assertEquals(confirmedLabel(11, null), "Підтвердили 11 грибників");
  assertEquals(confirmedLabel(22, null), "Підтвердили 22 грибники");
});

Deno.test("card: підтверджена відповідями — «Підтвердили N», двійник — попередження лишається", async () => {
  const d = db({
    "rpc.get_pick_card_guarded": {
      data: { ...foreign(), description: null, photo_path: null, taken_at: null, twin_alert: true, confirmations: 2,
        last_confirmed_at: "2026-11-20T10:00:00Z", confirmed_by_me: true },
      error: null,
    },
  });
  const { json } = await run(d, req("GET", CARD));
  assertEquals(json.data.confirmed_label, "Підтвердили 2 грибники, останнє — 20 листопада 2026 р.");
  assertEquals(json.data.confirmed_by_me, true);
  assertEquals(json.data.twin_warning_label, "Схожий на отруйного двійника — перевірте кожен гриб самі");
});

Deno.test("card: дії автора (B3.4) — вирішує сервер; чужа точка без дій", async () => {
  const actionsOf = async (row: Record<string, unknown>) =>
    (await run(db({ "rpc.get_pick_card_guarded": { data: { ...row, description: null, photo_path: null, taken_at: null }, error: null } }), req("GET", CARD)))
      .json.data.actions;
  // приватна «Не знаю» — публікувати не можна
  assertEquals(await actionsOf(own({ pick_type: "private", species_id: null, name_ua: null })), ["open_in_maps", "share", "edit_description", "delete"]);
  assertEquals(await actionsOf(own({ pick_type: "private" })), ["open_in_maps", "share", "make_public", "edit_description", "delete"]);
  assertEquals(await actionsOf(own()), ["open_in_maps", "make_private", "edit_description", "delete"]);
  assertEquals(await actionsOf(foreign()), []);
});

// ─── B3.8b: «Я теж знайшов тут» — кнопку бачить лише той, хто справді може ─────

Deno.test("card: чужа публічна — reply_found лише коли сервер дозволяє підтвердити і створити публічну", async () => {
  const cardRow = { ...foreign(), description: null, photo_path: null, taken_at: null };
  const actionsWith = async (extra: Results, isAnonymous = false, row: Record<string, unknown> = cardRow) =>
    (await run(db({ "rpc.get_pick_card_guarded": { data: row, error: null }, ...extra }), req("GET", CARD), storage(), isAnonymous))
      .json.data.actions;
  const ALLOW = {
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.can_create_pick": { data: [{ allowed: true, code: null, message: null }], error: null },
  };
  assertEquals(await actionsWith(ALLOW), ["reply_found"]);
  // рівень нижче «Лісовика» / тижневий ліміт
  assertEquals(await actionsWith({ ...ALLOW, "rpc.can_create_pick": { data: [{ allowed: false, code: "level_required" }], error: null } }), []);
  // спроби вичерпано / уже підтвердив / інший вид
  assertEquals(await actionsWith({ ...ALLOW, "rpc.can_confirm_pick": { data: { allowed: false, code: "attempts_exhausted" }, error: null } }), []);
  assertEquals(await actionsWith(ALLOW, false, { ...cardRow, confirmed_by_me: true }), []);
  // гість — ніколи; збій перевірки — кнопки немає
  assertEquals(await actionsWith(ALLOW, true), []);
  assertEquals(await actionsWith({ ...ALLOW, "rpc.can_confirm_pick": { data: null, error: { message: "boom" } } }), []);
});

Deno.test("card: reply_found перевіряється з видом точки й для публічних — без зайвих запитів для своїх", async () => {
  const d = db({
    "rpc.get_pick_card_guarded": { data: { ...foreign(), description: null, photo_path: null, taken_at: null }, error: null },
    "rpc.can_confirm_pick": { data: { allowed: true }, error: null },
    "rpc.can_create_pick": { data: [{ allowed: true }], error: null },
  });
  await run(d, req("GET", CARD));
  assertEquals(d.calls.find((c) => c.key === "rpc.can_confirm_pick")?.args[0], { p_user_id: USER, p_target_id: PICK, p_species_id: "boletus_edulis" });
  assertEquals(d.calls.find((c) => c.key === "rpc.can_create_pick")?.args[0], { p_user_id: USER, p_visibility: "public" });
  const mine = db({ "rpc.get_pick_card_guarded": { data: { ...own(), description: null, photo_path: null, taken_at: null }, error: null } });
  await run(mine, req("GET", CARD));
  assertEquals(mine.calls.find((c) => c.key === "rpc.can_confirm_pick"), undefined);
});

Deno.test("card: скарга на фото — лише чуже публічне видиме фото, один раз, не гість", async () => {
  const card = async (row: Record<string, unknown>, guest = false) =>
    (await run(db({ "rpc.get_pick_card_guarded": { data: row, error: null } }), req("GET", CARD), storage(), guest)).json.data;
  const photo = { photo_path: `picks/${PICK}.jpg` };
  assertEquals((await card(foreign(photo))).actions, ["report_photo"]);
  for (const [row, guest] of [[foreign(photo), true], [foreign(), false], [own(photo), false], [foreign({ ...photo, pick_type: "private", shared_from: "olena" }), false], [foreign({ ...photo, photo_reported_by_me: true }), false]] as const) {
    const c = await card(row, guest);
    assertEquals([c.photo_report_reasons, c.actions.includes("report_photo")], [[], false]);
  }
  assertEquals((await card(foreign({ ...photo, photo_reported_by_me: true }))).photo_reported_label, "Вашу скаргу на фото враховано");
  const hidden = await card(foreign({ photo_hidden: true }));
  assertEquals([hidden.photo_url, hidden.photo_hidden_label], [null, "Фото приховано після скарг"]);
  const mine = await card(own({ ...photo, photo_hidden: true }));
  assertEquals([mine.photo_url !== null, mine.photo_hidden_label], [true, "Це фото бачите лише ви: на нього поскаржилися кілька людей"]);
});

Deno.test("card: «Вид не підтверджено» і потреба перевірити фото перед публікацією", async () => {
  const card = async (row: Record<string, unknown>) =>
    (await run(db({ "rpc.get_pick_card_guarded": { data: row, error: null } }), req("GET", CARD))).json.data;
  const label = async (o: Record<string, unknown>) => (await card(foreign(o))).species_check_label !== null;
  assertEquals(await label({ photo_check: "unclear", species_match: false }), true);
  assertEquals(await label({ photo_check: "mushroom", species_match: false }), true);
  assertEquals(await label({ photo_check: "mushroom", species_match: true }), false);
  assertEquals(await label({ photo_check: "mushroom", species_match: false, verification_status: "verified" }), false);
  assertEquals(await label({}), false); // давня точка без перевірки
  const need = async (o: Record<string, unknown>) => (await card(own({ pick_type: "private", ...o }))).photo_check_needed;
  assertEquals([await need({}), await need({ photo_check: "not_mushroom" }), await need({ photo_check: "mushroom" }), await need({ photo_check: "unclear" })], [true, true, false, false]);
});


Deno.test("card: thumbnail marker is returned without changing authorization or URL cache policy", async () => {
  const d = db({ "rpc.get_pick_card_guarded": {
    data: { ...own({ pick_type: "private" }), photo_path: `picks/${PICK}-thumb.jpg` }, error: null,
  } });
  const { res, json, signed } = await run(d, req("GET", CARD));
  assertEquals(json.data.photo_thumbnail_only, true);
  assertEquals(signed, [[`picks/${PICK}-thumb.jpg`, 600]]);
  assertEquals(res.headers.get("Cache-Control"), "private, no-store");
});

Deno.test("card: provider diagnostic is not logged and a failed photo still permits reading the card", async () => {
  const st = storage(true);
  const marker = "synthetic-private-storage-detail";
  st.s.createSignedUrl = () => Promise.resolve({ data: null, error: { message: marker, details: marker, status: 503 } });
  const calls: unknown[][] = [];
  const original = console.warn;
  console.warn = (...args: unknown[]) => calls.push(args);
  try {
    const { res, json } = await run(db({ "rpc.get_pick_card_guarded": {
      data: own({ photo_path: `picks/${PICK}.jpg` }), error: null,
    } }), req("GET", CARD), st);
    assertEquals(res.status, 200);
    assertEquals(json.data.photo_url, null);
    assertEquals(res.headers.get("Cache-Control"), "private, no-store");
  } finally {
    console.warn = original;
  }
  assertEquals(calls.length, 1);
  assertEquals(Deno.inspect(calls).includes(marker), false);
});

Deno.test("map: private map responses must not be stored by HTTP caches", async () => {
  const { res, json } = await run(db({ "rpc.get_picks_map_guarded": {
    data: [own({ pick_type: "private" })], error: null,
  } }), req("GET", MAP));
  assertEquals(res.status, 200);
  assertEquals(json.data.points.length, 1);
  assertEquals(res.headers.get("Cache-Control"), "private, no-store");
});
