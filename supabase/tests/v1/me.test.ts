import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import {
  CURRENT_TERMS_VERSION,
  decideRegionChange,
  handleMe,
  REGION_NO_LOCAL_MAP_LABEL,
  type MePhotoStorage,
} from "../../functions/_shared/v1/me.ts";
import { type Call, mockDb, req, type Results, RL_OK, verifyAs } from "./mock-db.ts";

const NOW = new Date("2026-11-09T12:00:00Z");
const URL = "http://localhost/v1-me";
const hoursAgo = (h: number) => new Date(NOW.getTime() - h * 3600_000).toISOString();

function userRow(home_region_id: number | null) {
  return {
    id: "u1", name: "Олена Лісова", handle: "Олена_лісова", handle_changed_at: hoursAgo(24 * 40), avatar: null,
    rating: 0, total_verified_picks: 0, home_region_id, created_at: hoursAgo(100),
  };
}

function db(extra: Results = {}) {
  return mockDb({
    ...RL_OK,
    "users.select": { data: userRow(null), error: null },
    "regions.select": { data: { id: 10, slug: "kyivska", name: "Київська" }, error: null },
    "user_consents.select": { data: [], error: null },
    "region_change_log.select": { data: [], error: null },
    "rpc.find_region_by_slug": { data: [{ id: 10 }], error: null },
    "rpc.can_create_pick": { data: [{ allowed: true, code: null, message: null }], error: null },
    "rpc.get_pro_features": { data: [], error: null },
    ...extra,
  });
}

const run = (
  d: ReturnType<typeof mockDb>,
  r: Request,
  isAnonymous = false,
  photoStorage?: MePhotoStorage,
) =>
  handle((x) =>
    handleMe(x, {
      db: d,
      verify: verifyAs("u1", isAnonymous),
      now: () => NOW,
      photoStorage,
    })
  )(r);

const find = (d: ReturnType<typeof mockDb>, key: string): Call | undefined => d.calls.find((c) => c.key === key);

// ─── GET ───────────────────────────────────────────────────────────────────

Deno.test("v1-me GET: новий користувач → accept_terms; область — не крок онбордингу (ADR-016 §16.4)", async () => {
  const res = await run(db(), req("GET", URL));
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals(data.onboarding.next_step, "accept_terms");
  assertEquals(data.onboarding.region_done, false);
  assertEquals(data.home_region, null);
  assertEquals(data.region_change, { allowed: true, reason_label: "Оберіть область на вкладці «Карта»" });
  assertEquals(data.is_guest, false);
});

Deno.test("v1-me GET: згоди є, області немає → онбординг не тримає (профіль заповнено — done, без ніка — profile)", async () => {
  const consents = { "user_consents.select": { data: [{ doc: "eula" }, { doc: "privacy" }], error: null } };
  const guest = (await (await run(db(consents), req("GET", URL), true)).json()).data;
  assertEquals([guest.onboarding.next_step, guest.onboarding.region_done], ["done", false]);
  const account = (await (await run(db(consents), req("GET", URL))).json()).data;
  assertEquals([account.onboarding.next_step, account.onboarding.region_done], ["done", false]);
  const noHandle = { ...consents, "users.select": { data: { ...userRow(null), handle: null }, error: null } };
  const fresh = (await (await run(db(noHandle), req("GET", URL))).json()).data;
  assertEquals(fresh.onboarding.next_step, "profile");
});

Deno.test("v1-me GET: гість (ADR-001) → is_guest = true", async () => {
  const { data } = await (await run(db(), req("GET", URL), true)).json();
  assertEquals(data.is_guest, true);
});

Deno.test("v1-me GET: область є, згоди немає → accept_terms", async () => {
  const d = db({ "users.select": { data: userRow(10), error: null } });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.home_region.slug, "kyivska");
  assertEquals(data.onboarding.next_step, "accept_terms");
  assertEquals(data.onboarding.terms_version, CURRENT_TERMS_VERSION);
});

Deno.test("v1-me GET: область і обидві згоди → done", async () => {
  const d = db({
    "users.select": { data: userRow(10), error: null },
    "user_consents.select": { data: [{ doc: "eula" }, { doc: "privacy" }], error: null },
  });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.onboarding.next_step, "done");
});

Deno.test("v1-me GET: немає рядка users → 404 me_not_found", async () => {
  const res = await run(db({ "users.select": { data: null, error: null } }), req("GET", URL));
  assertEquals(res.status, 404);
});

// ─── PATCH: онбординг ──────────────────────────────────────────────────────

Deno.test("v1-me PATCH: перший вибір області → users.update + лог source=onboarding", async () => {
  const d = db();
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 200);
  assertEquals((find(d, "users.update")!.args[0] as Record<string, unknown>).home_region_id, 10);
  const log = find(d, "region_change_log.insert")!.args[0] as Record<string, unknown>;
  assertEquals(log.source, "onboarding");
  assertEquals(log.old_region_id, null);
});

Deno.test("v1-me PATCH: прийняття умов → дві згоди (eula + privacy)", async () => {
  const d = db();
  await run(d, req("PATCH", URL, { accept_terms_version: CURRENT_TERMS_VERSION }));
  const rows = find(d, "user_consents.upsert")!.args[0] as Array<Record<string, unknown>>;
  assertEquals(rows.map((r) => r.doc).sort(), ["eula", "privacy"]);
});

Deno.test("v1-me PATCH: застаріла версія умов → 409 terms_version_outdated", async () => {
  const res = await run(db(), req("PATCH", URL, { accept_terms_version: "2020-01" }));
  assertEquals(res.status, 409);
  assertEquals((await res.json()).error, "terms_version_outdated");
});

Deno.test("v1-me PATCH: порожнє тіло / невідомі поля → 400 invalid_body", async () => {
  assertEquals((await run(db(), req("PATCH", URL, {}))).status, 400);
  assertEquals((await run(db(), req("PATCH", URL, { foo: 1 }))).status, 400);
  assertEquals((await run(db(), req("PATCH", URL, [1]))).status, 400);
});

Deno.test("v1-me PATCH: невідомий slug → 404 region_not_found", async () => {
  const res = await run(db({ "rpc.find_region_by_slug": { data: [], error: null } }), req("PATCH", URL, { home_region_slug: "atlantis" }));
  assertEquals(res.status, 404);
});

// ─── PATCH: зміна області (ADR-016) ────────────────────────────────────────

const MAP_DOWNLOADED = { "download_events.select": { data: { item: "basemap" }, error: null } };

Deno.test("v1-me PATCH: виправлення протягом 24 год → дозволено, source=onboarding_fix", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(2) }], error: null },
    ...MAP_DOWNLOADED,
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 200);
  assertEquals((find(d, "region_change_log.insert")!.args[0] as Record<string, unknown>).source, "onboarding_fix");
});

Deno.test("v1-me PATCH: після 24 год без Pro → 403 region_change_not_allowed, без запису", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(30) }], error: null },
    ...MAP_DOWNLOADED,
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 403);
  assertEquals((await res.json()).error, "region_change_not_allowed");
  assertEquals(find(d, "users.update"), undefined);
  assertEquals(find(d, "region_change_log.insert"), undefined);
});

Deno.test("v1-me PATCH: та сама область → без запису в лог", async () => {
  const d = db({ "users.select": { data: userRow(10), error: null } });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 200);
  assertEquals(find(d, "region_change_log.insert"), undefined);
});

Deno.test("v1-me PATCH: офлайн карту ще не завантажено → зміна вільна навіть через тиждень, source=before_map (§16.4.5)", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(24 * 7) }], error: null },
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 200);
  assertEquals((find(d, "users.update")!.args[0] as Record<string, unknown>).home_region_id, 10);
  assertEquals((find(d, "region_change_log.insert")!.args[0] as Record<string, unknown>).source, "before_map");
});

Deno.test("v1-me PATCH: збій читання download_events → як «завантажено» (fail closed)", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(30) }], error: null },
    "download_events.select": { data: null, error: { message: "boom" } },
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 403);
  assertEquals(find(d, "users.update"), undefined);
});

Deno.test("v1-me GET: давня область, карти немає → «Змінити» дозволено з поясненням; карта є → правила ADR-016", async () => {
  const log = { "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(24 * 30) }], error: null } };
  const before = (await (await run(db({ "users.select": { data: userRow(10), error: null }, ...log }), req("GET", URL))).json()).data;
  assertEquals(before.region_change, { allowed: true, reason_label: "Поки офлайн карту не завантажено, область можна змінити" });
  const after = (await (await run(db({ "users.select": { data: userRow(10), error: null }, ...log, ...MAP_DOWNLOADED }), req("GET", URL))).json()).data;
  assertEquals(after.region_change.allowed, false);
});

// ─── Без офлайн карти на телефоні (PO 2026-12-10, ADR-016 §16.4.6) ─────────

Deno.test("v1-me GET ?map_on_device=0: карту колись завантажували, на телефоні її немає → «Змінити» дозволено", async () => {
  const log = { "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(24 * 30) }], error: null } };
  const me = (await (await run(
    db({ "users.select": { data: userRow(10), error: null }, ...log, ...MAP_DOWNLOADED }),
    req("GET", URL + "?map_on_device=0"),
  )).json()).data;
  assertEquals(me.region_change, { allowed: true, reason_label: REGION_NO_LOCAL_MAP_LABEL });
  // з картою на телефоні (або стара збірка без параметра) — як раніше
  for (const q of ["?map_on_device=1", ""]) {
    const withMap = (await (await run(
      db({ "users.select": { data: userRow(10), error: null }, ...log, ...MAP_DOWNLOADED }),
      req("GET", URL + q),
    )).json()).data;
    assertEquals(withMap.region_change.allowed, false);
  }
});

Deno.test("v1-me PATCH map_on_device=false: зміна дозволена, source=no_local_map", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(24 * 60) }], error: null },
    ...MAP_DOWNLOADED,
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska", map_on_device: false }));
  assertEquals(res.status, 200);
  assertEquals((find(d, "region_change_log.insert")!.args[0] as Record<string, unknown>).source, "no_local_map");
});

Deno.test("v1-me PATCH map_on_device=false: друга зміна за 30 днів → 403 з датою наступної", async () => {
  const d = db({
    "users.select": { data: userRow(5), error: null },
    "region_change_log.select": {
      data: [
        { source: "onboarding", changed_at: hoursAgo(24 * 90) },
        { source: "no_local_map", changed_at: hoursAgo(24 * 10) },
      ],
      error: null,
    },
    ...MAP_DOWNLOADED,
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska", map_on_device: false }));
  assertEquals(res.status, 403);
  const body = await res.json();
  assertEquals(body.error, "region_change_not_allowed");
  assertEquals(find(d, "region_change_log.insert"), undefined);
});

Deno.test("v1-me PATCH: map_on_device не boolean → 400 invalid_map_on_device", async () => {
  const res = await run(db(), req("PATCH", URL, { home_region_slug: "kyivska", map_on_device: "no" }));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_map_on_device");
});

Deno.test("decideRegionChange: без карти на телефоні — раз на 30 днів; потім 24 год на виправлення", () => {
  const noMap = (h: number) => ({ source: "no_local_map" as const, changed_at: hoursAgo(h) });
  const onb = { source: "onboarding" as const, changed_at: hoursAgo(24 * 100) };
  const first = decideRegionChange([onb], NOW, false, true, false);
  assertEquals(first.allowed && first.source, "no_local_map");
  // за 30 днів — ще раз ні; але протягом 24 год після цієї зміни — одне виправлення
  const fix = decideRegionChange([onb, noMap(2)], NOW, false, true, false);
  assertEquals(fix.allowed && fix.source, "onboarding_fix");
  const blocked = decideRegionChange([onb, noMap(24 * 10)], NOW, false, true, false);
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.reason_label.startsWith("Без карти на телефоні область можна змінити раз на 30 днів — наступна зміна з "), true);
  assertEquals(/\d{2}\.\d{2}\.\d{4}$/.test(blocked.reason_label), true);
  // через 30 днів — знову можна
  const again = decideRegionChange([onb, noMap(24 * 31)], NOW, false, true, false);
  assertEquals(again.allowed && again.source, "no_local_map");
  // карта на телефоні — правило не діє
  assertEquals(decideRegionChange([onb], NOW, false, true, true).allowed, false);
  // карту ще ні разу не завантажували — вільно, як і раніше
  const free = decideRegionChange([onb, noMap(1)], NOW, false, false, false);
  assertEquals(free.allowed && free.source, "before_map");
});

Deno.test("decideRegionChange: виправлення за 24 год рахується від останнього вибору до завантаження карти", () => {
  const log = [
    { source: "onboarding" as const, changed_at: hoursAgo(24 * 10) },
    { source: "before_map" as const, changed_at: hoursAgo(3) },
  ];
  const fix = decideRegionChange(log, NOW, false, true);
  assertEquals(fix.allowed && fix.source, "onboarding_fix");
  assertEquals(decideRegionChange([...log, { source: "onboarding_fix", changed_at: hoursAgo(1) }], NOW, false, true).allowed, false);
  const free = decideRegionChange([...log, { source: "onboarding_fix", changed_at: hoursAgo(1) }], NOW, false, false);
  assertEquals(free.allowed && free.source, "before_map");
});

Deno.test("decideRegionChange: правила ADR-016", () => {
  const onb = (h: number) => ({ source: "onboarding" as const, changed_at: hoursAgo(h) });
  assertEquals(decideRegionChange([onb(1)], NOW, false).allowed, true);
  assertEquals(decideRegionChange([onb(1), { source: "onboarding_fix", changed_at: hoursAgo(0.5) }], NOW, false).allowed, false);
  assertEquals(decideRegionChange([onb(48)], NOW, false).allowed, false);
  const pro = decideRegionChange([onb(48)], NOW, true);
  assertEquals(pro.allowed && pro.source, "pro");
  assertEquals(decideRegionChange([onb(48), { source: "pro", changed_at: hoursAgo(1) }], NOW, true).allowed, false);
  assertEquals(decideRegionChange([], NOW, false).allowed, false); // legacy-користувач без логу
});

Deno.test("v1-me DELETE: після видалення акаунта прибирає фото точок і папку користувача", async () => {
  const d = db({
    "mushroom_picks.select": {
      data: [
        { photo_url: "picks/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg" },
        { photo_url: null },
      ],
      error: null,
    },
  });
  const removeCalls: string[][] = [];
  const photoStorage = {
    list: (_prefix: string, options: { limit: number; offset: number }) =>
      Promise.resolve({
        data: options.offset === 0
          ? [{ id: "object-1", name: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.webp" }]
          : [],
        error: null,
      }),
    remove: (paths: string[]) => {
      assert(find(d, "rpc.delete_user_account"), "Storage remove має бути лише після успішного RPC");
      removeCalls.push(paths);
      return Promise.resolve({ error: null });
    },
  };
  const res = await run(d, req("DELETE", URL), false, photoStorage);
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data, { deleted: true });
  assertEquals(find(d, "rpc.delete_user_account")?.args[0], { p_user_id: "u1" });
  assertEquals(removeCalls, [[
    "picks/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg",
    "u1/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.webp",
  ]]);
});

Deno.test("v1-me DELETE: збій Storage не скасовує видалення акаунта і відповідь 200", async () => {
  const d = db({
    "mushroom_picks.select": {
      data: [{ photo_url: "picks/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg" }],
      error: null,
    },
  });
  const res = await run(d, req("DELETE", URL), false, {
    list: () => Promise.resolve({ data: [], error: null }),
    remove: () => Promise.resolve({ error: { message: "storage unavailable" } }),
  });
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data, { deleted: true });
  assertEquals(find(d, "rpc.delete_user_account")?.args[0], { p_user_id: "u1" });
});

// ─── Профіль: ім'я, нік, аватар, рівень (ADR-021 §21.2.1) ───────────────────

const consented = { "user_consents.select": { data: [{ doc: "eula" }, { doc: "privacy" }], error: null } };

Deno.test("v1-me GET: після Google без ніка (ім'я з Google латиницею) → крок profile; гостю — ні", async () => {
  const fresh = { ...userRow(10), name: "Olena Lisova", handle: null, handle_changed_at: null };
  const d = db({ ...consented, "users.select": { data: fresh, error: null } });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.onboarding.next_step, "profile");
  assertEquals(data.name, null); // латиницю не показуємо — людина введе ім'я українською
  assertEquals(data.avatar, { kind: "preset", id: "traveler_01" }); // за замовчуванням — перший «Мандрівник»
  assertEquals(data.level.label, "Мандрівник");
  const guest = await (await run(db({ ...consented, "users.select": { data: fresh, error: null } }), req("GET", URL), true)).json();
  assertEquals(guest.data.onboarding.next_step, "done");
  assertEquals(guest.data.handle, null);
});

Deno.test("v1-me PATCH: ім'я й нік → users.update з ключем унікальності; апостроф зведено", async () => {
  const d = db({ "users.select": { data: { ...userRow(10), handle: null, handle_changed_at: null }, error: null } });
  const res = await run(d, req("PATCH", URL, { name: "  Мар'яна   Лісова ", handle: "@Мар’яна_Лісова" }));
  assertEquals(res.status, 200);
  const patch = find(d, "users.update")?.args[0] as Record<string, unknown>;
  assertEquals(patch.name, "Марʼяна Лісова");
  assertEquals(patch.handle, "Марʼяна_Лісова");
  assertEquals(patch.handle_key, "марʼяна_лісова");
  assertEquals(patch.handle_changed_at, NOW.toISOString());
});

Deno.test("v1-me PATCH: нік латиницею / з ы / нецензурний / ім'я латиницею → 400", async () => {
  for (const [body, code] of [
    [{ handle: "olena" }, "invalid_handle"],
    [{ handle: "Олeна" }, "invalid_handle"], // латинська «e»
    [{ handle: "мыло_123" }, "invalid_handle"],
    [{ handle: "1олена" }, "invalid_handle"],
    [{ handle: "ол" }, "invalid_handle"],
    [{ handle: "хуйло" }, "handle_not_allowed"],
    [{ handle: "адмін" }, "handle_not_allowed"],
    [{ name: "Olena" }, "invalid_name"],
    [{ name: "Ж" }, "invalid_name"],
    [{ avatar: { kind: "standard", id: 21 } }, "invalid_avatar"],
  ] as const) {
    const res = await run(db(), req("PATCH", URL, body));
    assertEquals([res.status, (await res.json()).error], [400, code], JSON.stringify(body));
  }
});

Deno.test("v1-me PATCH: гість не має імені, ніка й аватара → 403 registration_required", async () => {
  const res = await run(db(), req("PATCH", URL, { handle: "грибник" }), true);
  assertEquals([res.status, (await res.json()).error], [403, "registration_required"]);
});

Deno.test("v1-me PATCH: зайнятий нік → 409 handle_taken; змінити нік раніше 30 днів → 409", async () => {
  const taken = db({ "users.update": { data: null, error: { code: "23505" } } });
  const res = await run(taken, req("PATCH", URL, { handle: "Петро" }));
  assertEquals([res.status, (await res.json()).error], [409, "handle_taken"]);
  const recent = db({ "users.select": { data: { ...userRow(10), handle_changed_at: hoursAgo(24 * 5) }, error: null } });
  const soon = await run(recent, req("PATCH", URL, { handle: "Петро" }));
  const body = await soon.json();
  assertEquals([soon.status, body.error], [409, "handle_change_too_soon"]);
  // Той самий нік іншими великими літерами — не зміна, обмеження не діє.
  const same = db({ "users.select": { data: { ...userRow(10), handle_changed_at: hoursAgo(24 * 5) }, error: null } });
  assertEquals((await run(same, req("PATCH", URL, { handle: "ОЛЕНА_ЛІСОВА" }))).status, 200);
});

Deno.test("v1-me GET ?check_handle: вільний / зайнятий / некоректний", async () => {
  const free = await (await run(db({ "users.select": { data: [], error: null } }), req("GET", `${URL}?check_handle=грибник`))).json();
  assertEquals(free.data, { handle: "грибник", available: true, reason: null });
  const busy = await (await run(db({ "users.select": { data: [{ id: "u2" }], error: null } }), req("GET", `${URL}?check_handle=грибник`))).json();
  assertEquals([busy.data.available, busy.data.reason], [false, "Нік @грибник уже зайнятий"]);
  const bad = await (await run(db(), req("GET", `${URL}?check_handle=gribnyk`))).json();
  assertEquals([bad.data.available, bad.data.reason], [false, "Нік — лише українськими літерами, без латиниці"]);
});

Deno.test("v1-me: конструктора більше немає — аватар лише готовий зі списку; наліпка конструктора → 400", async () => {
  const custom = await run(db(), req("PATCH", URL, { avatar: { kind: "custom", sticker: "dizzy" } }));
  assertEquals([custom.status, (await custom.json()).error], [400, "invalid_avatar"]);
  const unknown = await run(db(), req("PATCH", URL, { avatar: { kind: "preset", id: "nope" } }));
  assertEquals(unknown.status, 400);
});

Deno.test("v1-me GET: старі аватари (стандартний гриб, наліпка конструктора) → перший «Мандрівник»", async () => {
  for (const old of [{ kind: "standard", id: 3 }, { kind: "custom", sticker: "wow", hat: "cap" }]) {
    const d = db({ ...consented, "users.select": { data: { ...userRow(10), avatar: old }, error: null } });
    const { data } = await (await run(d, req("GET", URL))).json();
    assertEquals(data.avatar, { kind: "preset", id: "traveler_01" });
  }
});

Deno.test("Готові аватари: 40 у шести рівнях, id збігаються з картинками в застосунку", async () => {
  const { PRESET_AVATARS } = await import("../../functions/_shared/v1/avatars.ts");
  const count: Record<string, number> = {};
  for (const a of PRESET_AVATARS) count[a.level] = (count[a.level] ?? 0) + 1;
  assertEquals(count, { traveler: 10, tracker: 8, expert: 7, forester: 6, keeper: 5, master: 4 });
  assertEquals(new Set(PRESET_AVATARS.map((a) => a.id)).size, 40);
  for (const a of PRESET_AVATARS) {
    const file = new globalThis.URL(`../../../flutter_client/assets/avatars/${a.id}.webp`, import.meta.url);
    assert((await Deno.stat(file)).size > 0, `немає картинки ${a.id}`);
  }
});

Deno.test("v1-me PATCH avatar: відкритий рівнем — зберігається; вищого рівня → 403 з причиною", async () => {
  const d = db({ "users.select": { data: { ...userRow(10), rating: 120 }, error: null } }); // 120 балів — «Слідопит»
  assertEquals((await run(d, req("PATCH", URL, { avatar: { kind: "preset", id: "tracker_03" } }))).status, 200);
  assertEquals(find(d, "users.update")?.args[0], { avatar: { kind: "preset", id: "tracker_03" } });
  const locked = await run(db({ "users.select": { data: { ...userRow(10), rating: 120 }, error: null } }), req("PATCH", URL, { avatar: { kind: "preset", id: "keeper_01" } }));
  const body = await locked.json();
  assertEquals([locked.status, body.error, body.message], [403, "avatar_locked", "Відкриється на рівні «Хранитель лісу»"]);
  // «Грибознавець» (сертифікат знань) відкриває й «Лісовик»
  const forester = db({ "users.select": { data: { ...userRow(10), rating: 300 }, error: null } });
  assertEquals((await run(forester, req("PATCH", URL, { avatar: { kind: "preset", id: "expert_02" } }))).status, 200);
});

Deno.test("v1-me GET ?avatars: групи за рівнями із замками; гостю — лише перегляд", async () => {
  const d = db({ "users.select": { data: { ...userRow(10), rating: 120, avatar: { kind: "preset", id: "tracker_02" } }, error: null } });
  const { data } = await (await run(d, req("GET", `${URL}?avatars=1`))).json();
  assertEquals(data.current, { kind: "preset", id: "tracker_02" });
  assertEquals(data.can_change, true);
  assertEquals(data.groups.map((g: { label: string; open: boolean }) => [g.label, g.open]), [
    ["Мандрівник", true], ["Слідопит", true], ["Грибознавець", false], ["Лісовик", false], ["Хранитель лісу", false], ["Грибний Майстер", false],
  ]);
  assertEquals(data.groups[5].lock_label, "Відкриється на рівні «Грибний Майстер»");
  assertEquals(data.groups[0].avatars[1], { id: "traveler_02", title: "Лисичка", role: "Збирачка", open: true });
  const guest = await (await run(db({ "users.select": { data: { ...userRow(10), rating: 0 }, error: null } }), req("GET", `${URL}?avatars=1`), true)).json();
  assertEquals([guest.data.can_change, guest.data.reason_label], [false, "Змінити аватар можна після входу через Google або Apple"]);
});

// ─── PROD-001b: дозволи на точки й сертифікат знань у профілі ──────────────

/** can_create_pick за видимістю: що відповідає БД для private / public. */
function canCreate(byVisibility: Record<string, { allowed: boolean; code?: string; message?: string }>) {
  return (call: Call) => {
    const vis = (call.args[0] as { p_visibility: string }).p_visibility;
    const r = byVisibility[vis];
    return { data: [{ allowed: r.allowed, code: r.code ?? null, message: r.message ?? null }], error: null };
  };
}

Deno.test("v1-me GET picks: Мандрівник — приватні можна, публічні ні з причиною з БД", async () => {
  const d = db({
    ...consented,
    "users.select": { data: userRow(10), error: null },
    "rpc.can_create_pick": canCreate({
      private: { allowed: true },
      public: { allowed: false, code: "level_required", message: "Публічні точки — з рівня «Лісовик»." },
    }),
  });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.picks, {
    public_allowed: false,
    public_hint_label: "Публічні точки — з рівня «Лісовик».",
    private_allowed: true,
    private_hint_label: null,
  });
});

Deno.test("v1-me GET picks: Лісовик на межі — публічні можна, 5 з 5 приватних — підказка «видаліть одну»", async () => {
  const d = db({
    ...consented,
    "users.select": { data: { ...userRow(10), rating: 250 }, error: null },
    "rpc.can_create_pick": canCreate({
      private: { allowed: false, code: "private_limit_reached", message: "У вас 5 з 5 приватних точок — видаліть одну, щоб додати нову." },
      public: { allowed: true },
    }),
  });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals([data.level.label, data.picks.public_allowed, data.picks.private_allowed], ["Лісовик", true, false]);
  assertEquals(data.picks.private_hint_label, "У вас 5 з 5 приватних точок — видаліть одну, щоб додати нову.");
});

Deno.test("v1-me GET picks: гість — публічні лише після входу, БД про публічні не питаємо", async () => {
  const d = db({
    ...consented,
    "users.select": { data: userRow(10), error: null },
    "rpc.can_create_pick": canCreate({ private: { allowed: true }, public: { allowed: true } }),
  });
  const { data } = await (await run(d, req("GET", URL), true)).json();
  assertEquals([data.picks.public_allowed, data.picks.public_hint_label], [false, "Публічні точки — після входу через Google або Apple"]);
  assertEquals(data.picks.private_allowed, true);
  assertEquals(d.calls.filter((c: Call) => c.key === "rpc.can_create_pick").map((c: Call) => (c.args[0] as { p_visibility: string }).p_visibility), ["private"]);
});

Deno.test("v1-me GET: сертифікат знань → Грибознавець; збій can_create_pick не ламає профіль (picks = null)", async () => {
  const d = db({
    ...consented,
    "users.select": { data: { ...userRow(10), rating: 120, knowledge_certified_at: "2026-11-20T10:00:00Z" }, error: null },
    "rpc.can_create_pick": { data: null, error: { message: "boom" } },
  });
  const res = await run(d, req("GET", URL));
  const { data } = await res.json();
  assertEquals([res.status, data.level.id, data.level.label, data.picks], [200, "expert", "Грибознавець", null]);
});

Deno.test("v1-me GET: вибране в магазині (B9.6) — у профілі; гостю — порожньо, без запиту", async () => {
  const d = db({ "user_equipped.select": { data: [{ kind: "profile_bg", item_id: "bg_fireflies" }], error: null } });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.equipped, { profile_bg: "bg_fireflies" });
  const g = db({ "user_equipped.select": { data: [{ kind: "profile_bg", item_id: "bg_fireflies" }], error: null } });
  const guest = await (await run(g, req("GET", URL), true)).json();
  assertEquals(guest.data.equipped, {});
  assertEquals(g.calls.some((c) => c.key === "user_equipped.select"), false);
});

// ─── PATCH: «спори» за завантаження для офлайну (PO 2026-12-06) ─────────────

Deno.test("v1-me PATCH downloaded: акаунт → record_download і «+10 спор за офлайн карту»", async () => {
  const d = db({ "rpc.record_download": { data: { recorded: true, guest: false, awarded: true, amount: 10, balance: 10 }, error: null } });
  const res = await run(d, req("PATCH", URL, { downloaded: "basemap" }));
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals(data.download_bonus, { awarded: true, amount: 10, label: "+10 спор за офлайн карту" });
  assertEquals(find(d, "rpc.record_download")?.args[0], { p_user_id: "u1", p_item: "basemap" });
  assertEquals(d.calls.some((c) => c.key === "users.update"), false, "профіль не змінюється");
});

Deno.test("v1-me PATCH downloaded: повтор — без бонусу й без підпису", async () => {
  const d = db({ "rpc.record_download": { data: { recorded: true, guest: false, awarded: false, amount: null, balance: 30 }, error: null } });
  const { data } = await (await run(d, req("PATCH", URL, { downloaded: "ai_model" }))).json();
  assertEquals(data.download_bonus, { awarded: false, amount: null, label: null });
});

Deno.test("v1-me PATCH downloaded: гість — подія записана, підказка увійти", async () => {
  const d = db({ "rpc.record_download": { data: { recorded: true, guest: true, awarded: false, amount: null, balance: 0 }, error: null } });
  const { data } = await (await run(d, req("PATCH", URL, { downloaded: "catalog_photos" }), true)).json();
  assertEquals(data.download_bonus.awarded, false);
  assertEquals(data.download_bonus.label, "Увійдіть через Google або Apple — і отримаєте спори за фото довідника");
});

Deno.test("v1-me PATCH downloaded: невідоме завантаження → 400, RPC не викликається", async () => {
  const d = db();
  const res = await run(d, req("PATCH", URL, { downloaded: "everything" }));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_download");
  assertEquals(find(d, "rpc.record_download"), undefined);
});

Deno.test("v1-me PATCH downloaded: збій бонусу не зриває відповідь", async () => {
  const d = db({ "rpc.record_download": { data: null, error: { message: "boom" } } });
  const res = await run(d, req("PATCH", URL, { downloaded: "basemap" }));
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.download_bonus, { awarded: false, amount: null, label: null });
});

Deno.test("v1-me: Pro status only from DB for the caller; never from client metadata", async () => {
  const d = db({ "rpc.get_pro_features": { data: ["analysis_pro", "region_change_once", "picks_pro_limit"], error: null } });
  const { data } = await (await run(d, req("GET", URL))).json();
  assertEquals(data.is_pro, true);
  assertEquals(data.features, ["analysis_pro", "region_change_once", "picks_pro_limit"]);
  assertEquals(find(d, "rpc.get_pro_features")?.args[0], { p_user_id: "u1" });
  const free = (await (await run(db(), req("GET", URL))).json()).data;
  assertEquals([free.is_pro, free.features], [false, []]);
  const err = await run(db({ "rpc.get_pro_features": { data: null, error: "unavailable" } }), req("GET", URL));
  assertEquals(err.status, 503);
});

Deno.test("v1-me: Pro region write is checked atomically by the database", async () => {
  const d = db({
    "users.select": { data: userRow(20), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(48) }], error: null },
    "download_events.select": { data: [{item:"basemap"}], error: null },
    "rpc.get_pro_features": { data: ["region_change_once"], error: null },
    "rpc.apply_pro_region_change": { data: false, error: null },
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska" }));
  assertEquals(res.status, 403);
  assertEquals(find(d, "rpc.apply_pro_region_change")?.args[0], { p_user_id: "u1", p_old_region_id: 20, p_new_region_id: 10 });
  assertEquals(find(d, "users.update"), undefined);
  assertEquals(find(d, "region_change_log.insert"), undefined);
});


Deno.test("v1-me: combined Pro region/profile edit cannot consume one-time region change", async () => {
  const d = db({
    "users.select": { data: userRow(20), error: null },
    "region_change_log.select": { data: [{ source: "onboarding", changed_at: hoursAgo(48) }], error: null },
    "download_events.select": { data: [{ item: "basemap" }], error: null },
    "rpc.get_pro_features": { data: ["region_change_once"], error: null },
  });
  const res = await run(d, req("PATCH", URL, { home_region_slug: "kyivska", name: "Олена" }));
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_region_change");
  assertEquals(find(d, "rpc.apply_pro_region_change"), undefined);
  assertEquals(find(d, "users.update"), undefined);
});

Deno.test("extra region selection is only the signed-in user's authorized one-time action",async()=>{
  const free=db();
  const deny=await run(free,req("PATCH",URL,{extra_region_slug:"lvivska"}));
  assertEquals(deny.status,403);
  assertEquals(find(free,"rpc.select_extra_region"),undefined);
  const paid=db({
    "rpc.get_pro_features":{data:["second_region"],error:null},
    "rpc.select_extra_region":{data:"extra_region_change_not_allowed",error:null}
  });
  const blocked=await run(paid,req("PATCH",URL,{extra_region_slug:"lvivska"}));
  assertEquals(blocked.status,403);
  assertEquals(find(paid,"rpc.select_extra_region")?.args[0],{p_user_id:"u1",p_region_id:10});
  assertEquals(find(paid,"users.update"),undefined);
});
Deno.test("extra region profile preserves the chosen region after expiry",async()=>{
  const fixture:Results={
    "users.select":{data:{...userRow(20),extra_region_id:10},error:null},
    "regions.select":(c)=>({data:{id:c.filters[0][1],slug:"kyivska",name:"Київська"},error:null})
  };
  const {data}=await(await run(db(fixture),req("GET",URL))).json();
  assertEquals(data.extra_region.id,10);
  assertEquals(data.extra_region_active,false);
  const active=await(await run(db({...fixture,"rpc.get_pro_features":{data:["second_region"],error:null}}),req("GET",URL))).json();
  assertEquals(active.data.extra_region_active,true);
});
