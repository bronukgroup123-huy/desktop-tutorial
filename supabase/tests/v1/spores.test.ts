// B9.6a: екран «Спори» — GET v1-me?spores=1 (ADR-021 §21.6.1).
import { assert, assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { handle } from "../../functions/_shared/http.ts";
import { handleMe } from "../../functions/_shared/v1/me.ts";
import { SPORE_SOURCES, sporesLabel, sporesView } from "../../functions/_shared/v1/spores.ts";
import { mockDb, req, RL_OK, verifyAs } from "./mock-db.ts";

const NOW = new Date("2026-12-02T12:00:00Z");

Deno.test("Відмінки: 1 спора, 3 спори, 5 спор, 11–14 спор, 21 спора, 0 спор", () => {
  assertEquals([0, 1, 3, 5, 11, 14, 21, 22, 25, 101, 112].map(sporesLabel), [
    "0 спор", "1 спора", "3 спори", "5 спор", "11 спор", "14 спор", "21 спора", "22 спори", "25 спор", "101 спора", "112 спор",
  ]);
});

Deno.test("Джерела нарахувань — ті самі суми й ліміти, що в міграції", () => {
  const sql = Deno.readTextFileSync(new URL("../../migrations/20261202120000_spores_ledger.sql", import.meta.url));
  for (const s of SPORE_SOURCES) {
    assert(new RegExp(`'${s.id}',[^)]*, ${s.amount}\\)`).test(sql), `сума ${s.id} = ${s.amount} у SQL`);
  }
  assertEquals(SPORE_SOURCES.map((s) => s.id), ["safe_hike", "checklist", "trophy", "referral"]);
});

Deno.test("sporesView: баланс, історія з підписами, невідома причина й порожня відповідь", () => {
  const v = sporesView({
    balance: 18,
    history: [
      { delta: 15, reason: "safe_hike", created_at: "2026-12-01T15:00:00Z" },
      { delta: 3, reason: "checklist", created_at: "2026-12-01T09:00:00Z" },
      { delta: -40, reason: "shop", created_at: "2026-12-01T09:00:00Z" },
    ],
  });
  assertEquals(v.balance, 18);
  assertEquals(v.balance_label, "18 спор");
  const h = v.history as Array<Record<string, unknown>>;
  assertEquals(h.map((x) => [x.delta_label, x.label]), [["+15", "Безпечний похід"], ["+3", "Чек-лист перед походом"], ["−40", "Спори"]]);
  assert(typeof h[0].date_label === "string");
  assertEquals((v.earn as unknown[]).length, 4);
  const empty = sporesView(null);
  assertEquals([empty.balance, (empty.history as unknown[]).length], [0, 0]);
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
    "rpc.my_spores": { data: { balance: 50, history: [{ delta: 50, reason: "referral", created_at: "2026-12-02T10:00:00Z" }] }, error: null },
  });
  const res = await run(db);
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals([data.balance, data.balance_label, data.history[0].label], [50, "50 спор", "Запрошений друг"]);
  assertEquals(db.calls.find((c) => c.key === "rpc.my_spores")!.args[0], { p_user_id: "u1", p_limit: 20 });

  const broken = await run(mockDb({ ...RL_OK, "rpc.my_spores": { data: null, error: { message: "boom" } } }));
  assertEquals(broken.status, 500);
});
