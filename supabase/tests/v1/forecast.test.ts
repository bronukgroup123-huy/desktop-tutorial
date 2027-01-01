import { assertEquals, assertThrows } from "jsr:@std/assert@1.0.19";
import { handle, HttpError } from "../../functions/_shared/http.ts";
import { parseForecastBody, shapeSpecies } from "../../functions/_shared/v1/forecast.ts";
import { areaContains } from "../../functions/_shared/v1/analysis.ts";
import { handlePointForecast } from "../../functions/_shared/v1/point-forecast.ts";
import type { ForecastResult, ScoredSpecies } from "../../functions/_shared/forecast/types.ts";
import { mockDb, req, type Results, RL_OK, verifyAs } from "./mock-db.ts";

const SPECIES = {
  mushroom_type: "boletus_edulis",
  name_ua: "Білий гриб",
  score: 0.83,
  probability: "high",
  matched: ["temp 13 within fruiting range"],
  missed: [],
  wave: "autumn",
  where: "Південні схили",
} as unknown as ScoredSpecies;

Deno.test("v1-forecast: у відповіді немає числових ймовірностей (Заборона №1)", () => {
  const s = shapeSpecies(SPECIES)!;
  assertEquals("score" in s, false);
  assertEquals("probability" in s, false);
  assertEquals(Object.values(s).some((v) => typeof v === "number"), false);
  assertEquals(s.level, "high");
  assertEquals(s.level_label, "Висока ймовірність");
  assertEquals(s.level_color, "#22c55e");
});

Deno.test("v1-forecast: невідомий рівень → no_data", () => {
  const s = shapeSpecies({ ...SPECIES, probability: "weird" } as unknown as ScoredSpecies)!;
  assertEquals(s.level, "no_data");
});

Deno.test("v1-forecast: валідація тіла", () => {
  assertEquals(parseForecastBody({ lat: 50.4, lng: 30.5, date: "2026-11-09" }).lat, 50.4);
  const err = assertThrows(() => parseForecastBody({ lat: 200, lng: 30.5, date: "2026-11-09" }), HttpError);
  assertEquals(err.code, "invalid_body");
  assertThrows(() => parseForecastBody({ lat: 50, lng: 30, date: "09.11.2026" }), HttpError);
});

const NOW = new Date("2026-11-11T10:00:00Z");
const USER = "11111111-1111-4111-8111-111111111111";
const EWKB = "0101000020E61000000000000000803E403333333333334940"; // POINT(30.5 50.4)
const area = (o: Record<string, unknown> = {}) => ({ id: "a1", slot: 1, size_km: 5, center: EWKB, ...o });

async function call(body: Record<string, unknown>, opts: { results?: Results; pro?: boolean; fail?: boolean; noWeather?: boolean } = {}) {
  let engine = 0;
  const d = mockDb({
    ...RL_OK,
    "users.select": { data: { home_region_id: 10 }, error: null },
    "rpc.point_in_region": { data: true, error: null },
    "analysis_areas.select": { data: [area()], error: null },
    "rpc.analysis_begin": { data: [{ used: 1, day: "2026-11-11" }], error: null },
    ...opts.results,
  });
  const res = await handle((r) =>
    handlePointForecast(r, {
      db: d,
      verify: verifyAs(USER),
      now: () => NOW,
      hasAnalysisPro: () => Promise.resolve(opts.pro ?? false),
      forecast: (i) => {
        engine++;
        if (opts.fail) return Promise.reject(new Error("weather down"));
        return Promise.resolve({
          regionName: "Київська", date: i.date.toISOString().slice(0, 10), forest: "pine", top1: SPECIES, alternative: null, warnings: [], weather: opts.noWeather ? { source: "unavailable" } : null,
        } as unknown as ForecastResult);
      },
    })
  )(req("POST", "http://localhost/v1-forecast", { lat: 50.4, lng: 30.5, date: "2026-11-11", ...body }));
  return { status: res.status, json: await res.json(), engine, d, has: (k: string) => d.calls.some((c) => c.key === k) };
}

Deno.test("v1-forecast: точка поза своєю областю → 403", async () => {
  const r = await call({}, { results: { "rpc.point_in_region": { data: false, error: null } } });
  assertEquals([r.status, r.json.error, r.engine], [403, "outside_home_region", 0]);
  assertEquals(r.has("rpc.analysis_begin"), false);
});

Deno.test("v1-forecast: у своїй ділянці — прогноз і один аналіз із добового ліміту", async () => {
  const r = await call({});
  assertEquals([r.status, r.engine], [200, 1]);
  assertEquals(r.json.data.top1.level, "high");
  const c = r.d.calls.find((x) => x.key === "rpc.analysis_begin")!;
  const p_op = (c.args[0] as { p_op: string }).p_op;
  assertEquals(c.args[0], { p_op, p_user_id: USER, p_area_id: "a1", p_slot: 1, p_limit: 5 });
  // готово, але в ділянці нічого не зберігаємо
  assertEquals(r.d.calls.find((x) => x.key === "rpc.analysis_finish")!.args[0], { p_op, p_user_id: USER, p_result: null });
  assertEquals(r.has("rpc.analysis_cancel"), false);
});

Deno.test("v1-forecast: прогноз віддаємо лише з позначкою «готово» в базі", async () => {
  const down = { data: null, error: { message: "timeout" } };
  // записати не вдалося — прогнозу немає, і списання скасовано
  const lost = await call({}, { results: { "rpc.analysis_finish": down, "rpc.analysis_cancel": { data: "refunded", error: null } } });
  assertEquals([lost.status, lost.json.data, lost.has("rpc.analysis_cancel")], [500, undefined, true]);
  // загубилась лише відповідь: повтор це з'ясовує, а коли й він мовчить — стан операції
  let n = 0;
  const again = await call({}, { results: { "rpc.analysis_finish": () => { if (n++ === 0) throw new TypeError("connection reset"); return { data: null, error: null }; } } });
  assertEquals([again.status, n, again.has("rpc.analysis_cancel")], [200, 2, false]);
  const done = await call({}, { results: { "rpc.analysis_finish": down, "rpc.analysis_cancel": { data: "done", error: null } } });
  assertEquals([done.status, done.json.data.top1.level], [200, "high"]);
  // стану не дізнатися — не стверджуємо, що все добре
  const unknown = await call({}, { results: { "rpc.analysis_finish": down, "rpc.analysis_cancel": down } });
  assertEquals(unknown.status, 500);
});

Deno.test("v1-forecast: дні 4–7 — лише Pro, далі й у минулому — нікому", async () => {
  assertEquals((await call({ date: "2026-11-13" })).status, 200);
  const free = await call({ date: "2026-11-14" });
  assertEquals([free.status, free.json.error, free.engine], [403, "pro_required", 0]);
  assertEquals((await call({ date: "2026-11-17" }, { pro: true })).status, 200);
  assertEquals((await call({ date: "2026-11-18" }, { pro: true })).status, 422);
  assertEquals((await call({ date: "2026-11-10" })).status, 422);
});

Deno.test("v1-forecast: неіснуюча дата → 400, а не 500", async () => {
  for (const date of ["2026-13-45", "2026-02-30"]) {
    const r = await call({ date });
    assertEquals([r.status, r.json.error], [400, "invalid_body"]);
  }
});

Deno.test("v1-forecast: добовий ліміт вичерпано → 429; збій прогнозу ліміту не забирає", async () => {
  const over = await call({}, { results: { "rpc.analysis_begin": { data: [], error: null } } });
  assertEquals([over.status, over.json.error, over.engine], [429, "analysis_limit_reached", 0]);
  const failed = await call({}, { fail: true });
  assertEquals(failed.status, 500);
  assertEquals(failed.has("rpc.analysis_cancel"), true);
  const dry = await call({}, { noWeather: true });
  assertEquals([dry.status, dry.json.error, dry.has("rpc.analysis_cancel")], [503, "weather_unavailable", true]);
});

Deno.test("v1-forecast: лише точка у своїй ділянці; ділянка Pro без Pro закрита", async () => {
  const away = await call({ lat: 50.45 });
  assertEquals([away.status, away.json.error, away.engine], [409, "area_required", 0]);
  const locked = await call({}, { results: { "analysis_areas.select": { data: [area({ size_km: 10 })], error: null } } });
  assertEquals([locked.status, locked.json.error], [403, "pro_required"]);
  assertEquals(areaContains({ lat: 50.4, lng: 30.5 }, 5, 50.4 + 2.4 / 111.32, 30.5), true);
  assertEquals(areaContains({ lat: 50.4, lng: 30.5 }, 5, 50.4, 30.5 + 2.6 / (111.32 * Math.cos(50.4 * Math.PI / 180))), false);
});
