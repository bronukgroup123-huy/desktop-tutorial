// B9.6a: екран «Спори» — GET v1-me?spores=1 (ADR-021 §21.6.1); нарахування — ланцюжками в SQL.
import { assert, assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { handle } from "../../functions/_shared/http.ts";
import { handleMe } from "../../functions/_shared/v1/me.ts";
import { holdLabel, reasonLabel, sporesLabel, sporesView } from "../../functions/_shared/v1/spores.ts";
import { TROPHIES } from "../../functions/_shared/v1/trophy-catalog.ts";
import { mockDb, req, RL_OK, verifyAs } from "./mock-db.ts";

const NOW = new Date("2026-12-02T12:00:00Z");
const MIGRATION = new URL("../../migrations/20261202120000_spores_ledger.sql", import.meta.url);

const RULES = [
  { kind: "safe_hike", amount: 15, daily_cap: 1, hold_minutes: 120,
    params: { min_minutes: 30, max_minutes: 960, min_walked_m: 1000, min_points: 10, max_speed_kmh: 7 } },
  { kind: "checklist", amount: 3, daily_cap: 1, hold_minutes: 0, params: {} },
  { kind: "trophy", amount: 5, daily_cap: 2, hold_minutes: 4320, params: {} },
  { kind: "referral", amount: 50, daily_cap: null, hold_minutes: 1440, params: { inviter_limit: 5, redeem_days: 14 } },
];

Deno.test("Відмінки й витримка: 1 спора, 3 спори, 5 спор; через 2 год, через 3 доби", () => {
  assertEquals([0, 1, 3, 5, 11, 14, 21, 22, 25, 101, 112].map(sporesLabel), [
    "0 спор", "1 спора", "3 спори", "5 спор", "11 спор", "14 спор", "21 спора", "22 спори", "25 спор", "101 спора", "112 спор",
  ]);
  assertEquals([0, 30, 120, 1440, 4320, 7200].map(holdLabel), ["одразу", "через 30 хв", "через 2 год", "через 1 добу", "через 3 доби", "через 5 діб"]);
});

Deno.test("Трофеї в SQL (trophy_reward_spec) — ті самі показники й пороги, що в каталозі застосунку", () => {
  const sql = Deno.readTextFileSync(MIGRATION);
  const spec = new Map<string, [string | null, number]>([...sql.matchAll(/\('([a-z0-9_]+)', (?:'([a-z_]+)'|NULL), (\d+)\)/g)].map((m) => [m[1], [m[2] ?? null, Number(m[3])] as [string | null, number]]));
  assertEquals(spec.size, TROPHIES.length);
  for (const t of TROPHIES) assertEquals(spec.get(t.id), [t.metric as string | null, t.target], t.id);
});

Deno.test("Правила за замовчуванням у міграції — пороги, погоджені PO 2026-12-02", () => {
  const sql = Deno.readTextFileSync(MIGRATION);
  assert(sql.includes(`('safe_hike', 15, 1, 120,`));
  assert(sql.includes(`'{"min_minutes": 30, "max_minutes": 960, "min_walked_m": 1000, "min_points": 10, "max_speed_kmh": 7}'`));
  assert(sql.includes(`('checklist', 3, 1, 0, '{}')`));
  assert(sql.includes(`('trophy', 5, 2, 4320, '{}')`));
  assert(sql.includes(`('referral', 50, NULL, 1440, '{"inviter_limit": 5, "redeem_days": 14}')`));
});

Deno.test("Причини відмови — зрозумілі, з порогами з правил; невідома — загальна", () => {
  const hike = RULES[0];
  assertEquals(reasonLabel("hike_walked", hike), "Пройдено менше 1 км або замало точок GPS");
  assertEquals(reasonLabel("hike_duration", hike), "Тривалість не в межах 30 хв – 16 год");
  assertEquals(reasonLabel("inviter_limit", RULES[3]), "Уже отримано 5 бонусів за запрошення");
  assertEquals(reasonLabel("щось_нове", hike), "Не зараховано");
  const sql = Deno.readTextFileSync(MIGRATION);
  const chain = sql.slice(sql.indexOf("FUNCTION public.reward_chain"), sql.indexOf("FUNCTION public.trophy_reward_spec"));
  const steps = new Set([...chain.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]).filter((s) => !RULES.some((r) => r.kind === s)));
  steps.delete("hold");
  for (const s of [...steps, "expired", "revoked"]) assert(reasonLabel(s, hike) !== "Не зараховано", `немає підпису для кроку ${s}`);
});

Deno.test("sporesView: баланс, журнал, що в дорозі, що не зараховано, за що — з правил", () => {
  const v = sporesView({
    balance: 18,
    history: [
      { delta: 3, reason: "checklist", created_at: "2026-12-01T15:00:00Z" },
      { delta: 15, reason: "safe_hike", created_at: "2026-12-01T15:00:00Z" },
      { delta: -15, reason: "revoke", created_at: "2026-12-01T16:00:00Z" },
    ],
    claims: [
      { kind: "trophy", status: "held", reason: null, eligible_at: "2026-12-05T10:00:00Z", event_at: "2026-12-02T10:00:00Z" },
      { kind: "checklist", status: "pending", reason: null, eligible_at: null, event_at: "2026-12-02T09:00:00Z" },
      { kind: "safe_hike", status: "rejected", reason: "hike_speed", eligible_at: null, event_at: "2026-12-01T09:00:00Z" },
    ],
    rules: RULES,
  });
  assertEquals([v.balance, v.balance_label], [18, "18 спор"]);
  const h = v.history as Array<Record<string, unknown>>;
  assertEquals(h.map((x) => [x.delta_label, x.label]), [["+3", "Чек-лист перед походом"], ["+15", "Безпечний похід"], ["−15", "Скасовано"]]);
  const p = v.pending as Array<Record<string, unknown>>;
  assertEquals(p.map((x) => [x.label, x.amount_label]), [["Новий трофей", "+5"], ["Чек-лист перед походом", "+3"]]);
  assert(String(p[0].status_label).startsWith("Нарахується"));
  assert(String(p[0].status_label).includes("12:00"), "час за Києвом");
  assertEquals(p[1].status_label, "Перевіряється");
  assertEquals((v.rejected as Array<Record<string, unknown>>)[0].reason_label, "Швидкість не схожа на піший похід");
  const earn = v.earn as Array<Record<string, unknown>>;
  assertEquals(earn.map((x) => [x.id, x.amount_label]), [["safe_hike", "+15"], ["checklist", "+3"], ["trophy", "+5"], ["referral", "+50"]]);
  assertEquals(earn[0].limit_label, "раз на добу · зараховується через 2 год");
  assertEquals(earn[3].limit_label, "до 5 запрошень · зараховується через 1 добу");
  assert(String(earn[0].label).includes("від 30 хв і від 1 км"));
  const empty = sporesView(null);
  assertEquals([empty.balance, (empty.history as unknown[]).length, (empty.earn as unknown[]).length], [0, 0, 0]);
  assertEquals(sporesView({ balance: -5 }).balance, 0);
});

Deno.test("v1-me ?spores=1: гість → 403 без запиту до бази; акаунт → my_spores зі своїм id", async () => {
  const run = (db: ReturnType<typeof mockDb>, anon = false) =>
    handle((x) => handleMe(x, { db, verify: verifyAs("u1", anon), now: () => NOW }))(req("GET", "http://localhost/v1-me?spores=1"));
  const guestDb = mockDb({ ...RL_OK });
  const guest = await run(guestDb, true);
  assertEquals(guest.status, 403);
  assertEquals((await guest.json()).error, "registration_required");
  assertEquals(guestDb.calls.some((c) => c.key === "rpc.my_spores"), false);

  const db = mockDb({
    ...RL_OK,
    "rpc.my_spores": {
      data: { balance: 50, history: [{ delta: 50, reason: "referral", created_at: "2026-12-02T10:00:00Z" }], claims: [], rules: RULES },
      error: null,
    },
  });
  const res = await run(db);
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals([data.balance, data.balance_label, data.history[0].label, data.earn.length], [50, "50 спор", "Запрошений друг", 4]);
  assertEquals(db.calls.find((c) => c.key === "rpc.my_spores")!.args[0], { p_user_id: "u1", p_limit: 20 });

  const broken = await run(mockDb({ ...RL_OK, "rpc.my_spores": { data: null, error: { message: "boom" } } }));
  assertEquals(broken.status, 500);
});

Deno.test("спори: «за що» — завантаження для офлайну, по 10 один раз за кожне; в історії — підпис", () => {
  const v = sporesView({
    balance: 10,
    history: [{ delta: 10, reason: "download", created_at: "2026-12-06T10:00:00Z" }],
    claims: [],
    rules: [{ kind: "download", amount: 10, daily_cap: null, hold_minutes: 0, params: { items: ["basemap", "catalog_photos", "ai_model"] } }],
  });
  const earn = v.earn as Array<Record<string, unknown>>;
  assertEquals(earn[0], {
    id: "download",
    label: "Завантаження для офлайну: карта області, фото довідника, ШІ-розпізнавач",
    amount_label: "+10",
    limit_label: "за кожне — один раз",
  });
  assertEquals((v.history as Array<Record<string, unknown>>)[0].label, "Завантаження для офлайну");
});
