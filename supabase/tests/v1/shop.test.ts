// B9.6b: «Магазин» — v1-shop (ADR-021 §21.6.1). Покупка — ланцюжок у SQL (shop_buy), тут — валідація й тексти.
import { assert, assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { handle } from "../../functions/_shared/http.ts";
import { handleShop, seasonLabel, shopView } from "../../functions/_shared/v1/shop.ts";
import { mockDb, req, RL_OK, verifyAs } from "./mock-db.ts";

const ITEMS = [
  { id: "bg_birch_grove", kind: "profile_bg", title: "Березовий гай", price: 60, season_months: null, enabled: false, owned: true, equipped: true },
  { id: "bg_winter", kind: "profile_bg", title: "Зимовий ліс", price: 100, season_months: [12, 1, 2], enabled: true, owned: false, equipped: false },
  { id: "bg_autumn", kind: "profile_bg", title: "Золота осінь", price: 100, season_months: [9, 10, 11], enabled: true, owned: false, equipped: false },
  { id: "marker_red", kind: "pick_marker", title: "Червоний гриб", price: 30, season_months: null, enabled: true, owned: false, equipped: false },
  { id: "marker_gold", kind: "pick_marker", title: "Золотий гриб", price: 80, season_months: null, enabled: true, owned: false, equipped: false },
];

const run = (db: ReturnType<typeof mockDb>, method: string, body?: unknown, anon = false, path = "v1-shop") =>
  handle((x) => handleShop(x, { db, verify: verifyAs("u1", anon) }))(req(method, `http://localhost/${path}`, body));

Deno.test("seasonLabel: діапазон через Новий рік, один місяць, розрив, без сезону", () => {
  assertEquals(seasonLabel([12, 1, 2]), "грудень–лютий");
  assertEquals(seasonLabel([9, 10, 11]), "вересень–листопад");
  assertEquals(seasonLabel([5]), "травень");
  assertEquals(seasonLabel([3, 7]), "березень, липень");
  assertEquals(seasonLabel(null), null);
  assertEquals(seasonLabel([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]), null);
});

Deno.test("shopView: групи за видами, статуси (вибрано / не в сезон / бракує / можна), куплене вимкнене — видно", () => {
  const v = shopView({ balance: 50, month: 12, items: ITEMS }, false);
  const groups = v.groups as Array<{ kind: string; equipped_id: string | null; items: Array<Record<string, unknown>> }>;
  assertEquals(groups.map((g) => g.kind), ["profile_bg", "pick_marker"]);
  assertEquals(groups[0].equipped_id, "bg_birch_grove");
  const st = Object.fromEntries(groups.flatMap((g) => g.items).map((i) => [i.id, [i.status_label, i.available]]));
  assertEquals(st, {
    bg_birch_grove: ["Вибрано", false],
    bg_winter: ["Бракує 50 спор", true],
    bg_autumn: ["У продажу: вересень–листопад", false],
    marker_red: ["Можна купити", true],
    marker_gold: ["Бракує 30 спор", true],
  });
  assertEquals([v.balance_label, v.can_buy, v.guest_label], ["50 спор", true, null]);
});

Deno.test("shopView: гість бачить товари, але без балансу й куплених; підказка увійти", () => {
  const v = shopView({ balance: 999, month: 12, items: ITEMS }, true);
  assertEquals([v.balance, v.can_buy], [0, false]);
  assert(String(v.guest_label).includes("після входу"));
  const all = (v.groups as Array<{ items: Array<Record<string, unknown>> }>).flatMap((g) => g.items);
  assertEquals(all.some((i) => i.owned || i.equipped), false);
});

Deno.test("GET v1-shop → my_shop своїм id; гість — теж переглядає", async () => {
  const db = mockDb({ ...RL_OK, "rpc.my_shop": { data: { balance: 50, month: 12, items: ITEMS }, error: null } });
  const res = await run(db, "GET");
  assertEquals(res.status, 200);
  assertEquals(db.calls.find((c) => c.key === "rpc.my_shop")!.args[0], { p_user_id: "u1" });
  const guest = await run(mockDb({ ...RL_OK, "rpc.my_shop": { data: { items: ITEMS }, error: null } }), "GET", undefined, true);
  assertEquals(guest.status, 200);
  assertEquals((await guest.json()).data.can_buy, false);
});

Deno.test("POST buy: успіх — новий баланс і підпис; коди SQL → HTTP (402 з сумами, 409, 404, 403)", async () => {
  const okDb = mockDb({ ...RL_OK, "rpc.shop_buy": { data: { ok: true, balance: 20, price: 30, kind: "pick_marker", item_id: "marker_red" }, error: null } });
  const res = await run(okDb, "POST", { action: "buy", item_id: "marker_red" });
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals([data.balance_label, data.label], ["20 спор", "Куплено за 30 спор і вибрано"]);
  assertEquals(okDb.calls.find((c) => c.key === "rpc.shop_buy")!.args[0], { p_user_id: "u1", p_item_id: "marker_red" });

  const cases: Array<[Record<string, unknown>, number, string]> = [
    [{ ok: false, code: "not_enough_spores", balance: 20, price: 80 }, 402, "not_enough_spores"],
    [{ ok: false, code: "already_owned" }, 409, "already_owned"],
    [{ ok: false, code: "out_of_season" }, 409, "out_of_season"],
    [{ ok: false, code: "item_not_found" }, 404, "item_not_found"],
    [{ ok: false, code: "registration_required" }, 403, "registration_required"],
  ];
  for (const [data, status, code] of cases) {
    const r = await run(mockDb({ ...RL_OK, "rpc.shop_buy": { data, error: null } }), "POST", { action: "buy", item_id: "marker_gold" });
    assertEquals(r.status, status, code);
    const body = await r.json();
    assertEquals(body.error, code);
    if (code === "not_enough_spores") assert(String(body.message).includes("Бракує 60 спор"), body.message);
  }
  // невідомий код із бази — 500, а не «успіх»
  const weird = await run(mockDb({ ...RL_OK, "rpc.shop_buy": { data: { ok: false, code: "???" }, error: null } }), "POST", { action: "buy", item_id: "marker_gold" });
  assertEquals(weird.status, 500);
});

Deno.test("POST: валідація й гість — без запиту до бази", async () => {
  for (const body of [{ action: "buy", item_id: "Bad Id!" }, { action: "buy" }, { action: "equip", kind: "hat", item_id: "x1" }, { action: "sell" }, [1]]) {
    const db = mockDb({ ...RL_OK });
    const r = await run(db, "POST", body);
    assertEquals(r.status, 400, JSON.stringify(body));
    assertEquals(db.calls.some((c) => c.key.startsWith("rpc.shop_")), false);
  }
  const db = mockDb({ ...RL_OK });
  const guest = await run(db, "POST", { action: "buy", item_id: "marker_red" }, true);
  assertEquals(guest.status, 403);
  assertEquals(db.calls.some((c) => c.key.startsWith("rpc.shop_")), false);
});

Deno.test("POST equip: вибрати своє / стандартний (null); не куплено — 409", async () => {
  const db = mockDb({ ...RL_OK, "rpc.shop_equip": { data: { ok: true }, error: null } });
  assertEquals((await run(db, "POST", { action: "equip", kind: "profile_bg", item_id: null })).status, 200);
  assertEquals(db.calls.find((c) => c.key === "rpc.shop_equip")!.args[0], { p_user_id: "u1", p_kind: "profile_bg", p_item_id: null });
  const r = await run(mockDb({ ...RL_OK, "rpc.shop_equip": { data: { ok: false, code: "not_owned" }, error: null } }), "POST", { action: "equip", kind: "pick_marker", item_id: "marker_gold" });
  assertEquals([r.status, (await r.json()).error], [409, "not_owned"]);
});

Deno.test("Невідомий шлях — 404; збій бази — 500", async () => {
  assertEquals((await run(mockDb({ ...RL_OK }), "GET", undefined, false, "v1-shop/other")).status, 404);
  assertEquals((await run(mockDb({ ...RL_OK, "rpc.my_shop": { data: null, error: { message: "boom" } } }), "GET")).status, 500);
});

Deno.test("loadEquipped: вид → товар; невідомі види й зламані рядки — пропускаємо; збій бази — порожньо", async () => {
  const { loadEquipped } = await import("../../functions/_shared/v1/shop.ts");
  const db = mockDb({
    "user_equipped.select": {
      data: [
        { kind: "profile_bg", item_id: "bg_winter" },
        { kind: "trophy_shelf", item_id: "shelf_oak" },
        { kind: "hat", item_id: "x" },
        { kind: "share_card", item_id: null },
      ],
      error: null,
    },
  });
  assertEquals(await loadEquipped(db, "u1"), { profile_bg: "bg_winter", trophy_shelf: "shelf_oak" });
  assertEquals(await loadEquipped(db, "u1", ["profile_bg"]), { profile_bg: "bg_winter" });
  assertEquals(await loadEquipped(mockDb({ "user_equipped.select": { data: null, error: { message: "boom" } } }), "u1"), {});
});
