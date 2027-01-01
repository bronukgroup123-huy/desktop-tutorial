// Сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19).
import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import { handleWaveAlerts, waveStartAlert } from "../../functions/_shared/v1/wave-alerts.ts";
import { mockDb, RL_OK } from "./mock-db.ts";

const USER = "11111111-1111-4111-8111-111111111111";
const AREA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const EWKB = "0101000020E61000000000000000803E403333333333334940";
const NOW = new Date("2026-11-15T06:00:00Z"); // 08:00 у Києві

const dayWith = (wave: unknown, level = "high") => ({
  date: "2026-11-15",
  top1: { mushroom_type: "flammulina_velutipes", name_ua: "Зимовий опеньок", level, wave },
  alternative: null,
});
const saved = (wave: unknown, level = "high") => ({
  result_version: 6,
  days: [dayWith(wave, level)],
  best_day: { date: "2026-11-17", label: "Найкращий день: неділя" },
});

Deno.test("waveStartAlert: 1–2-й день хвилі, рівень від середнього — сповіщення; інакше — ні", () => {
  const a = waveStartAlert(saved({ phase: "flush", day: 2, days: 20 }), "2026-11-15")!;
  assertEquals(a.species, "flammulina_velutipes");
  assertEquals(a.waveStart, "2026-11-14");
  assertEquals(a.title, "Зимовий опеньок: хвиля почалась");
  assertEquals(a.body, "2-й день хвилі з 20. Найкращий день: неділя. Подивіться прогноз ділянки.");
  assertEquals(waveStartAlert(saved({ phase: "flush", day: 5, days: 20 }), "2026-11-15"), null);
  assertEquals(waveStartAlert(saved({ phase: "flush", day: 1, days: 20 }, "low"), "2026-11-15"), null);
  assertEquals(waveStartAlert(saved({ phase: "maturing" }), "2026-11-15"), null);
});

function deps(o: { gone?: string[]; claimFails?: number; endFails?: number; outcome?: string; attempt?: number; send?: { ok: boolean; unregistered?: boolean; disabled?: boolean }; throws?: boolean; tokens?: string[]; clock?: () => number; rating?: number; lastAt?: string; wave?: unknown; slot?: number; size?: number; pro?: boolean } = {}) {
  const sent: Array<{ token: string; title: string; tag: string }> = [];
  const person = { user_id: USER, tokens: o.tokens ?? ["tok-aaaaaaaaaaaaaaaaaaaaaaaa"], attempt: 1 };
  let claims = 0, ends = 0;
  const groups = [[person], [person]].slice(0, o.clock ? 2 : 1);
  const db = mockDb({
    ...RL_OK,
    "rpc.wave_alert_lease": () => ({ data: groups.shift() ?? [], error: null }),
    "rpc.wave_alert_finish": { data: null, error: null },
    "rpc.wave_alert_remaining": { data: { waiting: 0, failed: 0, unconfirmed: 2 }, error: null },
    "rpc.wave_alert_end": () => o.endFails && ends++ < o.endFails ? { data: null, error: { code: "x" } } : { data: true, error: null },
    "analysis_areas.select": {
      data: [{
        id: AREA, slot: o.slot ?? 1, size_km: o.size ?? 5, center: EWKB, label: "Броники",
        last_analyzed_at: o.lastAt ?? "2026-11-15T05:00:00Z",
        last_result: saved(o.wave ?? { phase: "flush", day: 1, days: 20 }),
      }],
      error: null,
    },
    "users.select": { data: { home_region_id: 10, rating: o.rating ?? 60 }, error: null },
    "rpc.point_in_region": { data: true, error: null },
    "rpc.wave_alert_begin": () =>
      o.claimFails && claims++ < o.claimFails
        ? { data: null, error: { code: "x" } }
        : { data: [{ lease: o.outcome ? null : "lease-1", attempt: o.attempt ?? 1, outcome: o.outcome ?? "held" }], error: null },
    "rpc.wave_alert_device_ok": (c: { args: unknown[] }) => ({ data: !(o.gone ?? []).includes((c.args[0] as { p_token: string }).p_token), error: null }),
    "rpc.drop_push_device_of": { data: null, error: null },
  });
  return {
    db,
    sent,
    deps: {
      db,
      hasAnalysisPro: () => Promise.resolve(o.pro ?? false),
      verify: () => Promise.resolve(null),
      now: () => NOW,
      clock: o.clock,
      serviceKeys: ["svc"],
      verifyScheduleToken: (token: string) => Promise.resolve(token === "oidc-valid"),
      forecast: () => Promise.reject(new Error("not expected")),
      send: (token: string, msg: { title: string; tag: string }) => {
        sent.push({ token, title: msg.title, tag: msg.tag });
        if (o.throws) return Promise.reject(new TypeError("network"));
        return Promise.resolve(token.startsWith("bad-") ? { ok: false } : o.send ?? { ok: true });
      },
    },
  };
}

const post = (key = "svc") =>
  new Request("http://localhost/v1-wave-alerts", { method: "POST", headers: { "x-mr-server-key": key } });
const oidcPost = (token: string) =>
  new Request("http://localhost/v1-wave-alerts", {
    method: "POST",
    headers: { "x-mr-github-oidc": token },
  });

Deno.test("v1-wave-alerts: «Слідопит» — одне сповіщення на хвилю; вдруге — без дубля", async () => {
  const d = deps();
  const res = await handle((r) => handleWaveAlerts(r, d.deps as never))(post());
  const json = await res.json();
  assertEquals(res.status, 200);
  assertEquals(json.data, { users: 1, areas: 1, sent: 1, skipped: 0, remaining: 0, failed: 0, unconfirmed: 2 });
  assertEquals(d.sent[0].title, "Зимовий опеньок: хвиля почалась");
  const claim = d.db.calls.find((c) => c.key === "rpc.wave_alert_begin")!.args[0] as Record<string, unknown>;
  assertEquals([claim.p_species, claim.p_wave_start], ["flammulina_velutipes", "2026-11-15"]);

  const again = deps({ outcome: "accepted" });
  const r2 = await (await handle((r) => handleWaveAlerts(r, again.deps as never))(post())).json();
  assertEquals(r2.data.sent, 0);
  assertEquals(again.sent.length, 0);
});

Deno.test("v1-wave-alerts: без доступу (не Pro, рейтинг < 51) — пропуск; недійсний токен — прибрати", async () => {
  const low = deps({ rating: 10 });
  const r = await (await handle((x) => handleWaveAlerts(x, low.deps as never))(post())).json();
  assertEquals([r.data.sent, r.data.skipped], [0, 1]);

  const bad = deps({ send: { ok: false, unregistered: true } });
  await handle((x) => handleWaveAlerts(x, bad.deps as never))(post());
  // лише в того, кому надсилали: токен міг перейти до іншого акаунта
  assertEquals(bad.db.calls.find((c) => c.key === "rpc.drop_push_device_of")!.args[0], { p_user_id: USER, p_token: "tok-aaaaaaaaaaaaaaaaaaaaaaaa" });
});

Deno.test("v1-wave-alerts: лише з довіреним server-side API key", async () => {
  const d = deps();
  const res = await handle((r) => handleWaveAlerts(r, d.deps as never))(post("wrong"));
  assertEquals(res.status, 401);
  const missing = await handle((r) => handleWaveAlerts(r, d.deps as never))(
    new Request("http://localhost/v1-wave-alerts", { method: "POST" }),
  );
  assertEquals(missing.status, 401);
  const bearerOnly = await handle((r) => handleWaveAlerts(r, d.deps as never))(
    new Request("http://localhost/v1-wave-alerts", {
      method: "POST",
      headers: { Authorization: "Bearer svc" },
    }),
  );
  assertEquals(bearerOnly.status, 401);
  const apiKeyOnly = await handle((r) => handleWaveAlerts(r, d.deps as never))(
    new Request("http://localhost/v1-wave-alerts", {
      method: "POST",
      headers: { apikey: "svc" },
    }),
  );
  assertEquals(apiKeyOnly.status, 401);
});

Deno.test("v1-wave-alerts: приймає лише перевірений GitHub Actions OIDC token", async () => {
  const d = deps();
  const valid = await handle((r) => handleWaveAlerts(r, d.deps as never))(oidcPost("oidc-valid"));
  assertEquals(valid.status, 200);

  const invalid = await handle((r) => handleWaveAlerts(r, d.deps as never))(oidcPost("oidc-wrong"));
  assertEquals(invalid.status, 401);
});


Deno.test("v1-wave-alerts: expired Pro preserves areas but does not refresh or notify locked areas", async () => {
  const d = deps({ slot: 2, size: 10, rating: 60 });
  const r = await (await handle((x) => handleWaveAlerts(x, d.deps as never))(post())).json();
  assertEquals([r.data.sent, r.data.skipped], [0, 1]);
  assertEquals(d.db.calls.some((c) => c.key === "rpc.save_analysis_result_guarded"), false);
  const active = deps({ slot: 2, size: 10, pro: true, rating: 0 });
  const p = await (await handle((x) => handleWaveAlerts(x, active.deps as never))(post())).json();
  assertEquals(p.data.sent, 1);
});

const call = async (d: ReturnType<typeof deps>) => await (await handle((x) => handleWaveAlerts(x, d.deps as never))(post())).json();
const rpcArgs = (d: ReturnType<typeof deps>, name: string) =>
  d.db.calls.filter((c) => c.key === `rpc.${name}`).map((c) => c.args[0] as Record<string, unknown>);

Deno.test("v1-wave-alerts: збій push — хвилю не позначено надісланою, людину перевірять ще раз", async () => {
  const d = deps({ send: { ok: false } });
  assertEquals((await call(d)).data.sent, 0);
  // бронь хвилі знято — наступна спроба зможе надіслати
  assertEquals(rpcArgs(d, "wave_alert_end"), [{ ...rpcArgs(d, "wave_alert_begin")[0], p_lease: "lease-1", p_accepted: false }]);
  assertEquals(rpcArgs(d, "wave_alert_finish"), [{ p_user_id: USER, p_day: "2026-11-15", p_attempt: 1, p_ok: false }]);

  // один із двох телефонів сповіщено — без повтору, щоб не було дубля
  const half = deps({ tokens: ["bad-token", "tok-b"] });
  assertEquals((await call(half)).data.sent, 1);
  assertEquals(rpcArgs(half, "wave_alert_end").map((x) => x.p_accepted), [true]);
  assertEquals(rpcArgs(half, "wave_alert_finish")[0].p_ok, true);

  // push вимкнено на сервері: не надіслано, але й повторювати нема сенсу
  const off = deps({ send: { ok: false, disabled: true } });
  await call(off);
  assertEquals([rpcArgs(off, "wave_alert_end")[0].p_accepted, rpcArgs(off, "wave_alert_finish")[0].p_ok], [false, true]);
});

Deno.test("v1-wave-alerts: сповіщення вимкнули або телефон змінив акаунт, поки рахували, — не надсилаємо", async () => {
  const d = deps({ tokens: ["tok-gone", "tok-b"], gone: ["tok-gone"] });
  assertEquals((await call(d)).data.sent, 1);
  assertEquals(d.sent.map((s) => s.token), ["tok-b"]);
  const none = deps({ tokens: ["tok-gone"], gone: ["tok-gone"] });
  assertEquals((await call(none)).data.sent, 0);
  assertEquals([rpcArgs(none, "wave_alert_end")[0].p_accepted, rpcArgs(none, "wave_alert_finish")[0].p_ok], [false, true]);
});

Deno.test("v1-wave-alerts: хвилю не вдалося забронювати — нічого не надіслано, перевіримо ще раз", async () => {
  const d = deps({ claimFails: 1 });
  assertEquals((await call(d)).data.sent, 0);
  assertEquals([d.sent.length, rpcArgs(d, "wave_alert_finish")[0].p_ok], [0, false]);
});

Deno.test("v1-wave-alerts: надсилання обірвалось — бронь знято, інші телефони людини не забуто", async () => {
  const d = deps({ throws: true, tokens: ["tok-a", "tok-b"] });
  assertEquals((await call(d)).data.sent, 0);
  assertEquals([d.sent.length, rpcArgs(d, "wave_alert_end")[0].p_accepted, rpcArgs(d, "wave_alert_finish")[0].p_ok], [2, false, false]);
});

Deno.test("v1-wave-alerts: прийнято, але підсумок не записався — ще раз; зовсім не записався — людину перевірять знову", async () => {
  const once = deps({ endFails: 1 });
  assertEquals((await call(once)).data.sent, 1);
  assertEquals([rpcArgs(once, "wave_alert_end").map((x) => x.p_accepted), rpcArgs(once, "wave_alert_finish")[0].p_ok], [[true, true], true]);
  const never = deps({ endFails: 9 });
  await call(never);
  assertEquals([never.sent.length, rpcArgs(never, "wave_alert_finish")[0].p_ok], [1, false]);
  // повторне сповіщення замінить перше на екрані: позначка та сама для тієї самої хвилі
  assertEquals(never.sent[0].tag, `wave:${AREA}:flammulina_velutipes:2026-11-15`);
});

Deno.test("v1-wave-alerts: хвилю просто зараз надсилає інший процес — не дублюємо й перевіряємо згодом", async () => {
  const d = deps({ outcome: "busy" });
  await call(d);
  // чекати — не невдала спроба
  assertEquals([d.sent.length, rpcArgs(d, "wave_alert_end").length, rpcArgs(d, "wave_alert_finish").length], [0, 0, 0]);
  assertEquals(rpcArgs(d, "wave_alert_defer"), [{ p_user_id: USER, p_day: "2026-11-15", p_attempt: 1 }]);
});

Deno.test("v1-wave-alerts: три спроби обірвались — не надсилаємо вчетверте й не кажемо «надіслано»", async () => {
  const d = deps({ outcome: "exhausted", attempt: 3 });
  const { data } = await call(d);
  assertEquals([d.sent.length, data.sent, data.unconfirmed, rpcArgs(d, "wave_alert_finish")[0].p_ok], [0, 0, 2, true]);
  // невідома відповідь бази — не «все гаразд»
  const odd = deps({ outcome: "?" });
  await call(odd);
  assertEquals([odd.sent.length, rpcArgs(odd, "wave_alert_finish")[0].p_ok], [0, false]);
});

Deno.test("v1-wave-alerts: назви ділянки немає в сповіщенні — її видно на заблокованому екрані", async () => {
  const d = deps();
  await call(d);
  assertEquals(JSON.stringify(d.sent).includes("Броники"), false);
});

Deno.test("v1-wave-alerts: аналіз не вдався — ще раз, а не «перевірено»", async () => {
  const d = deps({ lastAt: "2026-11-13T05:00:00Z" }); // старий результат: потрібен новий прогноз, а він падає
  assertEquals((await call(d)).data.skipped, 1);
  assertEquals(rpcArgs(d, "wave_alert_finish")[0].p_ok, false);
});

Deno.test("v1-wave-alerts: після ліміту часу нових людей не бере", async () => {
  let t = 0;
  const quick = deps({ clock: () => t += 1000 });
  assertEquals((await call(quick)).data.users, 2);
  t = 0;
  const slow = deps({ clock: () => t += 60_000 });
  assertEquals((await call(slow)).data.users, 1);
});

Deno.test("v1-wave-alerts: розклад бази — відповідь одразу, людей перевіряємо після неї", async () => {
  const work: Promise<void>[] = [];
  const run = (d: ReturnType<typeof deps>, headers: Record<string, string>) =>
    handle((r) => handleWaveAlerts(r, { ...d.deps, background: (w: Promise<void>) => work.push(w) } as never))(
      new Request("http://localhost/v1-wave-alerts", { method: "POST", headers }),
    );
  const d = deps();
  let open = () => {};
  const gate = new Promise<void>((resolve) => open = resolve);
  const send = d.deps.send;
  d.deps.send = (async (token: string, msg: { title: string; tag: string }) => {
    await gate;
    return send(token, msg);
  }) as typeof send;
  const res = await run(d, { "x-mr-server-key": "svc", "x-mr-background": "1" });
  assertEquals([res.status, (await res.json()).data, d.sent.length, work.length], [202, { started: true }, 0, 1]);
  open();
  await work[0];
  assertEquals([d.sent.length, rpcArgs(d, "wave_alert_finish")[0].p_ok], [1, true]);

  // без ключа — нічого; без прохання про фон — як раніше, з підсумком
  const stranger = deps();
  assertEquals((await run(stranger, { "x-mr-background": "1" })).status, 401);
  assertEquals([stranger.db.calls.length, work.length], [0, 1]);
  const usual = await run(deps(), { "x-mr-server-key": "svc" });
  assertEquals([usual.status, (await usual.json()).data.sent, work.length], [200, 1, 1]);
});

Deno.test("v1-wave-alerts: збій у фоні не кидає необроблену помилку; нових людей бере не довше 30 секунд", async () => {
  const work: Promise<void>[] = [];
  const req = () => new Request("http://localhost/v1-wave-alerts", { method: "POST", headers: { "x-mr-server-key": "svc", "x-mr-background": "1" } });
  const run = (d: unknown) => handle((r) => handleWaveAlerts(r, d as never))(req());
  const db = mockDb({ ...RL_OK, "rpc.wave_alert_lease": { data: null, error: { code: "x" } } });
  assertEquals((await run({ ...deps().deps, db, background: (w: Promise<void>) => work.push(w) })).status, 202);
  await work[0];

  for (const [step, people] of [[14_000, 2], [31_000, 1]]) {
    let t = 0;
    const d = deps({ clock: () => t += step });
    await run({ ...d.deps, background: (w: Promise<void>) => work.push(w) });
    await work.at(-1);
    assertEquals(rpcArgs(d, "wave_alert_finish").length, people);
  }
});
