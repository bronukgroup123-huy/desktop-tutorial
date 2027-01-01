import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import {
  guardianMessage,
  handleGuardian,
  handleGuardianTick,
  handleTelegramWebhook,
  kyivWhen,
  type HikeRow,
  type PushMessage,
  clockOffset,
  validatePoints,
} from "../../functions/_shared/v1/guardian.ts";
import { type Call, mockDb, req, type Results, RL_OK, verifyAs } from "./mock-db.ts";

const URL = "http://localhost/v1-guardian";
const OLENA = "11111111-1111-4111-8111-111111111111";
const PETRO = "22222222-2222-4222-8222-222222222222";
const IRA = "33333333-3333-4333-8333-333333333333";
const HIKE = "99999999-9999-4999-8999-999999999999";
const NOW = new Date("2026-11-20T10:00:00Z");

const users: Record<string, { id: string; handle: string; name: string; avatar: null }> = {
  [OLENA]: { id: OLENA, handle: "Олена_лісова", name: "Олена", avatar: null },
  [PETRO]: { id: PETRO, handle: "Петро", name: "Петро", avatar: null },
  [IRA]: { id: IRA, handle: "Ірина", name: "Ірина", avatar: null },
};

function hike(over: Partial<HikeRow> = {}): HikeRow {
  return {
    id: HIKE, owner_id: OLENA, client_id: "c1", status: "active",
    route: [{ lat: 50.4, lng: 28.6, label: "Машина" }],
    started_at: "2026-11-20T07:00:00Z", expected_return: "2026-11-20T14:00:00Z",
    last_lat: 50.41234, last_lng: 28.61234, last_accuracy: 12, last_at: "2026-11-20T09:55:00Z",
    last_signal_at: "2026-11-20T09:56:00Z", battery: 64, gps_issue_at: null,
    check_sent_at: null, alert_sent_at: null, sos_at: null, sos_revision: 0, closed_at: null, ...over,
  };
}

const filter = (c: Call, k: string) => c.filters.find(([f]) => f === k)?.[1];

function db(extra: Results = {}) {
  return mockDb({
    ...RL_OK,
    "users.select": (c) => {
      const id = filter(c, "id");
      if (Array.isArray(id)) return { data: id.map((x) => users[x as string]).filter(Boolean), error: null };
      return { data: users[id as string] ?? null, error: null };
    },
    "rpc.push_tokens_of": (c) => ({ data: [`tok-${(c.args[0] as { p_user: string }).p_user.slice(0, 4)}`], error: null }),
    ...extra,
  });
}

/** Черга тривог у пам'яті: ті самі правила «забрати → записати результат», що в міграції. */
type Kind = "sos" | "alert" | "guardian_left" | "check" | "alert_owner";
function outbox(kind: Kind, over: { recipient?: string; revision?: number; prompts?: Array<[Kind, string]> } = {}) {
  const rows = (["push", "telegram"] as const).map((channel, i) => ({
    id: i + 1, hike_id: HIKE, recipient_id: over.recipient ?? PETRO, kind, channel, owner_id: OLENA,
    expected_return: "2026-11-20T14:00:00Z", status: "pending", sos_revision: over.revision ?? 0, attempt: 0,
  }));
  // Питання власнику — теж рядки черги, лише push.
  for (const [k, who] of over.prompts ?? []) rows.push({ ...rows[0], id: rows.length + 1, recipient_id: who, kind: k });
  const results: Results = {
    "rpc.guardian_outbox_take": () => {
      const due = rows.filter((r) => r.status === "pending");
      due.forEach((r) => {
        r.status = "leased";
        r.attempt++;
      });
      return { data: due, error: null };
    },
    "rpc.guardian_outbox_result": (c) => {
      const p = c.args[0] as { p_id: number; p_ok: boolean; p_attempt: number };
      const row = rows.find((r) => r.id === p.p_id)!;
      if (row.status === "leased" && (p.p_ok || row.attempt === p.p_attempt)) row.status = p.p_ok ? "sent" : "pending";
      return { data: null, error: null };
    },
    "guardian_outbox.select": (c) => ({
      data: rows.filter((r) => c.filters.every(([k, v]) => !(k in r) || (Array.isArray(v) ? v.includes(r[k as keyof typeof r]) : r[k as keyof typeof r] === v))),
      error: null,
    }),
  };
  return { rows, results };
}

type Sent = Array<{ token: string; msg: PushMessage; urgent: boolean }>;

function run(d: ReturnType<typeof mockDb>, r: Request, as = OLENA, opts: { anon?: boolean; sent?: Sent; tg?: string[]; pro?: boolean; proLookup?: () => Promise<boolean> } = {}) {
  return handle((x) =>
    handleGuardian(x, {
      db: d,
      verify: verifyAs(as, opts.anon ?? false),
      now: () => NOW,
      send: (token, msg, urgent) => {
        opts.sent?.push({ token, msg, urgent });
        return Promise.resolve({ ok: true });
      },
      telegram: (_chat, text) => {
        opts.tg?.push(text);
        return Promise.resolve(true);
      },
      telegramBot: "GrybRadarBot",
      hasGuardians3: opts.proLookup ?? (() => Promise.resolve(opts.pro ?? false)),
      randomCode: () => "CODE_abcdefghijklmnop",
    })
  )(r);
}

const COORDS = /\d{2}\.\d{3,}/;

Deno.test("v1-guardian: гість → 403 registration_required (ADR-001, B4.7)", async () => {
  const res = await run(db(), req("GET", URL), OLENA, { anon: true });
  assertEquals(res.status, 403);
  assertEquals((await res.json()).error, "registration_required");
});

Deno.test("v1-guardian invite: лише друга; другу — прохання push", async () => {
  const notFriend = await run(db({ "rpc.are_friends": { data: false, error: null } }), req("POST", URL, { action: "invite", user_id: PETRO }));
  assertEquals(notFriend.status, 403);
  assertEquals((await notFriend.json()).error, "not_friends");

  const sent: Sent = [];
  const d = db({ "rpc.are_friends": { data: true, error: null }, "guardian_links.select": { data: [], error: null } });
  const res = await run(d, req("POST", URL, { action: "invite", user_id: PETRO }), OLENA, { sent });
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.status, "pending");
  const ins = d.calls.find((c) => c.key === "guardian_links.insert")!;
  assertEquals((ins.args[0] as { status: string }).status, "pending");
  assertEquals(sent[0].msg.body, "@Олена_лісова просить вас бути Наглядачем у поході");
});

Deno.test("v1-guardian start: маршрут обов'язковий, Наглядач — обов'язково, 2 без Pro → pro_required", async () => {
  const base = { action: "start", expected_return: "2026-11-20T15:00:00Z", client_id: "c1" };
  const noRoute = await run(db(), req("POST", URL, { ...base, route: [], guardian_ids: [PETRO] }));
  assertEquals((await noRoute.json()).error, "route_required");
  const noGuard = await run(db(), req("POST", URL, { ...base, route: [{ lat: 50.4, lng: 28.6 }], guardian_ids: [] }));
  assertEquals((await noGuard.json()).error, "guardian_required");
  const two = await run(db(), req("POST", URL, { ...base, route: [{ lat: 50.4, lng: 28.6 }], guardian_ids: [PETRO, IRA] }));
  assertEquals(two.status, 403);
  assertEquals((await two.json()).error, "pro_required");
  const tooSoon = await run(db(), req("POST", URL, { ...base, expected_return: "2026-11-20T10:05:00Z", route: [{ lat: 50.4, lng: 28.6 }], guardian_ids: [PETRO] }));
  assertEquals(tooSoon.status, 422);
});

Deno.test("v1-guardian start: Наглядач не погодився → 403; погодився → похід і push без координат", async () => {
  const body = { action: "start", expected_return: "2026-11-20T15:00:00Z", client_id: "c1", route: [{ lat: 50.4, lng: 28.6, label: "Машина" }], guardian_ids: [PETRO] };
  const pending = db({ "hikes.select": { data: null, error: null }, "guardian_links.select": { data: [{ guardian_id: PETRO, status: "pending" }], error: null } });
  const r1 = await run(pending, req("POST", URL, body));
  assertEquals((await r1.json()).error, "guardian_not_accepted");

  const sent: Sent = [];
  const tg: string[] = [];
  const d = db({
    "hikes.select": { data: null, error: null },
    "guardian_links.select": { data: [{ guardian_id: PETRO, status: "accepted" }], error: null },
    "rpc.hike_start": { data: hike({ expected_return: "2026-11-20T15:00:00Z" }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null },
  });
  const res = await run(d, req("POST", URL, body), OLENA, { sent, tg });
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals(data.hike.status, "active");
  assertEquals(data.hike.expected_return_label, "17:00");
  assertEquals(data.hike.guardians[0].handle, "Петро");
  assertEquals(data.hike.actions.map((a: { id: string }) => a.id), ["extend", "finish"]);
  assertEquals(sent.length, 1);
  assertEquals(sent[0].token, "tok-2222");
  assert(!COORDS.test(sent[0].msg.body), sent[0].msg.body);
  assert(!COORDS.test(tg[0]), tg[0]);
  const started = d.calls.find((c) => c.key === "rpc.hike_start")!.args[0] as Record<string, unknown>;
  assertEquals(started.p_guardians, [PETRO]);
  assertEquals(started.p_owner, OLENA);
  assertEquals(data.hike.guardian_missing, false);

  // Наглядач відмовився між перевіркою і записом; похід уже відкрито іншим запитом.
  const accepted = {
    "hikes.select": { data: null, error: null },
    "guardian_links.select": { data: [{ guardian_id: PETRO, status: "accepted" }], error: null },
  };
  const raced = await run(db({ ...accepted, "rpc.hike_start": { data: null, error: { code: "P0001", message: "guardian_not_accepted" } } }), req("POST", URL, body));
  assertEquals([raced.status, (await raced.json()).error], [403, "guardian_not_accepted"]);
  const twice = await run(db({ ...accepted, "rpc.hike_start": { data: null, error: { code: "23505", message: "duplicate" } } }), req("POST", URL, body));
  assertEquals([twice.status, (await twice.json()).error], [409, "hike_already_active"]);
});

Deno.test("v1-guardian track: точка з поганою точністю — у трек з позначкою, але не «останнє місце»", async () => {
  const d = db({
    "hikes.select": { data: hike(), error: null }, "rpc.hike_track_apply": { data: [hike()], error: null }, "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const res = await run(d, req("POST", URL, {
    action: "track", hike_id: HIKE, battery: 41,
    points: [
      { lat: 50.42, lng: 28.62, t: "2026-11-20T09:58:00Z", acc: 9 },
      { lat: 50.9, lng: 28.9, t: "2026-11-20T09:59:00Z", acc: 450 },
      { lat: 50.1, lng: 28.1, t: "2026-11-20T06:00:00Z", acc: 5 }, // до старту — відкинуто
    ],
  }));
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.accepted, 2);
  const up = d.calls.find((c) => c.key === "hike_points.upsert")!;
  const rows = up.args[0] as Array<{ low_accuracy: boolean }>;
  assertEquals(rows.map((r) => r.low_accuracy), [false, true]);
  const put = d.calls.find((c) => c.key === "rpc.hike_track_apply")!.args[0] as Record<string, unknown>;
  assertEquals([put.p_lat, put.p_battery, put.p_gps_issue], [50.42, 41, true]);
});

Deno.test("v1-guardian track: чужий похід → 404", async () => {
  const d = db({ "hikes.select": { data: hike({ owner_id: IRA }), error: null } });
  const res = await run(d, req("POST", URL, { action: "track", hike_id: HIKE, points: [] }));
  assertEquals(res.status, 404);
});

Deno.test("v1-guardian ?hike: Наглядач бачить трек і текст для 112; чужий і після закриття — 404 (B4.9)", async () => {
  const d = db({
    "hikes.select": { data: hike(), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "hike_points.select": { data: [{ lat: 50.41, lng: 28.61, accuracy: 10, low_accuracy: false, recorded_at: "2026-11-20T09:00:00Z" }], error: null },
  });
  const res = await run(d, req("GET", `${URL}?hike=${HIKE}`), PETRO);
  assertEquals(res.status, 200);
  const { data } = await res.json();
  assertEquals(data.hike.track.length, 1);
  assertEquals(data.hike.route[0].label, "Машина");
  assertEquals(data.hike.rescue.coords_label, "50.41234, 28.61234");
  assert(data.hike.rescue.sms_text.includes("50.41234, 28.61234"));
  assert(!data.hike.rescue.sms_text.includes("http"));
  assertEquals(data.hike.battery_label, "Батарея 64 %");

  const stranger = await run(d, req("GET", `${URL}?hike=${HIKE}`), IRA);
  assertEquals(stranger.status, 404);

  const closed = db({ "hikes.select": { data: hike({ status: "closed", closed_at: NOW.toISOString() }), error: null }, "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null } });
  assertEquals((await run(closed, req("GET", `${URL}?hike=${HIKE}`), PETRO)).status, 404);
});

Deno.test("v1-guardian sos: тривога Наглядачам одразу, термінова, без координат", async () => {
  const sent: Sent = [];
  const tg: string[] = [];
  const d = db({
    ...outbox("sos").results,
    "hikes.select": { data: hike(), error: null },
    "hikes.update": { data: hike({ status: "sos", sos_at: NOW.toISOString() }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null },
  });
  const res = await run(d, req("POST", URL, { action: "sos", hike_id: HIKE }), OLENA, { sent, tg });
  assertEquals(res.status, 200);
  const data = (await res.json()).data;
  assertEquals(data.hike.actions[0].id, "sos_cancel");
  assertEquals(data.hike.sos_dispatch, "provider_accepted");
  assertEquals(data.hike.sos_at, NOW.toISOString());
  assertEquals(data.hike.sos_revision, 0);
  assert(data.done_label.includes("не підтверджено"));
  assert(!data.hike.detail_label.includes("сповіщено"));
  assertEquals(sent[0].urgent, true);
  assertEquals(sent[0].msg.body, "@Олена_лісова — SOS. Відкрийте застосунок");
  assertEquals(tg[0], "🔴 SOS\n@Олена_лісова — SOS. Відкрийте застосунок");
});

Deno.test("v1-guardian SOS: немає Наглядача — немає повідомлень і заяви про доставку", async () => {
  const d = db({
    "hikes.select": { data: hike(), error: null },
    "hikes.update": { data: hike({ status: "sos", sos_at: NOW.toISOString() }), error: null },
    "hike_guardians.select": { data: [], error: null },
  });
  const sent: Sent = [];
  const r = await run(d, req("POST", URL, { action: "sos", hike_id: HIKE, sos_revision: 0 }), OLENA, { sent });
  const { data } = await r.json();
  assertEquals(data.hike.sos_dispatch, "no_guardians");
  assertEquals(data.hike.status, "sos");
  assert(data.done_label.includes("немає Наглядачів"));
  assertEquals(sent.length, 0);
});

Deno.test("v1-guardian SOS: збій push не приховує результат Telegram, отримання не обіцяємо", async () => {
  for (const accepted of [false, true]) {
    const d = db({
      ...outbox("sos").results,
      "hikes.select": { data: hike(), error: null },
      "hikes.update": { data: hike({ status: "sos", sos_at: NOW.toISOString() }), error: null },
      "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
      "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null },
    });
    const res = await handle((x) => handleGuardian(x, {
      db: d, verify: verifyAs(OLENA), now: () => NOW,
      send: () => Promise.reject(new Error("offline")),
      telegram: () => Promise.resolve(accepted),
    }))(req("POST", URL, { action: "sos", hike_id: HIKE }));
    const { data } = await res.json();
    assertEquals(data.hike.sos_dispatch, accepted ? "provider_accepted" : "unconfirmed");
    assert(data.done_label.includes("не підтверджено"));
  }
});

Deno.test("v1-guardian SOS: одночасні запити, повтор, скасування і запізнілий повтор", async () => {
  let row = hike();
  const sent: Sent = [];
  let transitions = 0;
  // Черга наповнюється лише зміною стану (у БД це робить тригер).
  const queue = outbox("sos");
  queue.rows.forEach((x) => x.status = "none");
  const d = db({
    ...queue.results,
    "hikes.select": () => ({ data: { ...row }, error: null }),
    "hikes.update": (c) => {
      const matches = c.filters.every(([name, value]) => {
        if (name === "status!=") return row.status !== value;
        return row[name as keyof HikeRow] === value;
      });
      if (!matches) return { data: null, error: null };
      transitions++;
      row = { ...row, ...(c.args[0] as Partial<HikeRow>) };
      queue.rows.forEach((x) => {
        x.status = row.status === "sos" ? "pending" : "cancelled";
        x.sos_revision = row.sos_revision;
      });
      return { data: row, error: null };
    },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const act = (action: string, sos_revision: number) =>
    run(d, req("POST", URL, { action, hike_id: HIKE, sos_revision }), OLENA, { sent });
  const responses = await Promise.all([act("sos", 0), act("sos", 0)]);
  for (const r of responses) assertEquals((await r.json()).data.hike.status, "sos");
  const repeat = (await (await act("sos", 0)).json()).data;
  // Повтор не дублює прийняте сервісом і чесно повертає попередній результат.
  assertEquals(repeat.hike.sos_dispatch, "provider_accepted");
  assertEquals(transitions, 1);
  assertEquals(sent.length, 1);
  const cancel = (await (await act("sos_cancel", 0)).json()).data;
  assertEquals(cancel.hike.status, "active");
  assertEquals(cancel.hike.sos_revision, 1);
  assertEquals(cancel.hike.sos_at, null);
  const stale = await act("sos", 0);
  assertEquals(stale.status, 409);
  assertEquals((await stale.json()).error, "sos_changed");
  assertEquals(transitions, 2);
  assertEquals(sent.map((it) => it.msg.data.type), ["hike_sos", "hike_sos_cancel"]);
  assertEquals((await act("sos", 1)).status, 200);
  assertEquals((await act("sos_cancel", 0)).status, 409);
  assertEquals(row.status, "sos");
});

Deno.test("v1-guardian «Так, все добре» під час тривоги — Наглядачам «все добре»; finish — «вдома»", async () => {
  const sent: Sent = [];
  const d = db({
    "hikes.select": { data: hike({ status: "alert", check_sent_at: "2026-11-20T09:40:00Z" }), error: null },
    "hikes.update": { data: hike({ status: "active", expected_return: "2026-11-20T10:30:00Z" }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const res = await run(d, req("POST", URL, { action: "ok", hike_id: HIKE }), OLENA, { sent });
  assertEquals(res.status, 200);
  const patch = d.calls.find((c) => c.key === "hikes.update")!.args[0] as Record<string, unknown>;
  assertEquals(patch.status, "active");
  assertEquals(sent[0].msg.body, "@Олена_лісова відповідає: все добре");

  const sent2: Sent = [];
  const d2 = db({
    "hikes.select": { data: hike(), error: null },
    "hikes.update": { data: hike({ status: "closed", closed_at: NOW.toISOString() }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const fin = await (await run(d2, req("POST", URL, { action: "finish", hike_id: HIKE }), OLENA, { sent: sent2 })).json();
  assertEquals(fin.data.hike, null);
  assertEquals(sent2[0].msg.body, "@Олена_лісова вдома. Похід завершено");
});

Deno.test("v1-guardian GET: Наглядач бачить картку грибника; тривожні — згори", async () => {
  const d = db({
    "guardian_links.select": (c) => filter(c, "owner_id") === PETRO
      ? { data: [], error: null }
      : { data: [{ owner_id: OLENA, status: "accepted" }, { owner_id: IRA, status: "pending" }], error: null },
    "hike_guardians.select": { data: [{ hike_id: HIKE }, { hike_id: "88888888-8888-4888-8888-888888888888" }], error: null },
    "hikes.select": (c) => filter(c, "owner_id") === PETRO
      ? { data: null, error: null }
      : { data: [hike(), hike({ id: "88888888-8888-4888-8888-888888888888", owner_id: IRA, status: "sos" })], error: null },
    "guardian_telegram.select": { data: null, error: null },
  });
  const { data } = await (await run(d, req("GET", URL), PETRO)).json();
  assertEquals(data.watched.length, 2);
  assertEquals(data.watched[0].status, "sos");
  assertEquals(data.watched[0].alarm, true);
  assertEquals(data.watched[1].last_signal_label, "Останній сигнал 4 хв тому");
  assertEquals(data.invites.length, 1);
  assertEquals(data.invites[0].actions[0].id, "accept_invite");
  assertEquals(data.watching[0].handle, "Олена_лісова");
  assertEquals(data.limits.max_guardians_per_hike, 1);
  assertEquals(data.telegram, { available: true, linked: false });
});

Deno.test("v1-guardian-tick: лише service_role; «Все добре?» грибнику, тривога — Наглядачам", async () => {
  const unauth = await handle((x) => handleGuardianTick(x, { db: db(), serviceKey: "svc" }))(req("POST", "http://x/v1-guardian-tick", {}));
  assertEquals(unauth.status, 401);

  const sent: Sent = [];
  const tg: string[] = [];
  const d = db({
    ...outbox("alert", { prompts: [["check", OLENA], ["alert_owner", OLENA]] }).results,
    "rpc.hike_tick": { data: [{ hike_id: HIKE, kind: "check", owner_id: OLENA }, { hike_id: HIKE, kind: "alert", owner_id: OLENA }], error: null },
    "hikes.select": { data: hike({ status: "alert" }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null },
  });
  const res = await handle((x) =>
    handleGuardianTick(x, {
      db: d, serviceKey: "svc", now: () => NOW,
      send: (token, msg, urgent) => { sent.push({ token, msg, urgent }); return Promise.resolve({ ok: true }); },
      telegram: (_c, t) => { tg.push(t); return Promise.resolve(true); },
    })
  )(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  assertEquals(res.status, 200);
  assertEquals(sent.map((s) => [s.token, s.msg.data.type]), [
    ["tok-2222", "hike_alert"],
    ["tok-1111", "hike_check"],
    ["tok-1111", "hike_alert_owner"],
  ]);
  assertEquals(tg.length, 1);
  assert(!COORDS.test(tg[0]));
  assertEquals(sent[2].msg.title, "Тривога активна");
});

Deno.test("v1-guardian-tick: збій чи зависання в одному поході не забирає «Все добре?» в інших", async () => {
  const sent: Sent = [];
  const d = db({
    ...outbox("check", { recipient: PETRO, prompts: [["check", IRA]] }).results,
    "users.select": { data: null, error: { message: "db down" } },
    "hikes.select": { data: null, error: { message: "db down" } },
    "rpc.hike_tick": {
      data: [
        { hike_id: HIKE, kind: "autoclose", owner_id: OLENA },
        { hike_id: HIKE, kind: "check", owner_id: PETRO },
        { hike_id: HIKE, kind: "check", owner_id: IRA },
      ],
      error: null,
    },
  });
  let free = () => {};
  const res = await handle((x) =>
    handleGuardianTick(x, {
      db: d, serviceKey: "svc", now: () => NOW,
      // Перший телефон «висить», доки не надіслано другому.
      send: async (token, msg, urgent) => {
        if (sent.length === 0 && token === "tok-2222") await new Promise<void>((r) => free = r);
        sent.push({ token, msg, urgent });
        free();
        return { ok: true };
      },
    })
  )(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  assertEquals(res.status, 200);
  assertEquals(sent.map((s) => [s.token, s.msg.data.type]), [["tok-3333", "hike_check"], ["tok-2222", "hike_check"]]);
});

Deno.test("v1-guardian track: похід завершили, поки йшов запит, — 409, місце не дописано", async () => {
  let reads = 0;
  const d = db({
    "hikes.select": () => ({ data: hike({ status: reads++ === 0 ? "active" : "closed" }), error: null }),
    "hikes.update": { data: null, error: null },
  });
  const res = await run(d, req("POST", URL, { action: "track", hike_id: HIKE, points: [{ lat: 50.42, lng: 28.62, t: "2026-11-20T09:58:00Z", acc: 9 }] }));
  assertEquals([res.status, (await res.json()).error], [409, "hike_closed"]);
});

Deno.test("v1-guardian telegram_link → посилання на бота з кодом; webhook прив'язує чат лише з секретом", async () => {
  const d = db();
  const { data } = await (await run(d, req("POST", URL, { action: "telegram_link" }))).json();
  assertEquals(data.url, "https://t.me/GrybRadarBot?start=CODE_abcdefghijklmnop");
  const saved = d.calls.find((c) => c.key === "telegram_link_codes.insert")!.args[0] as { code_hash: string };
  assert(!saved.code_hash.includes("CODE")); // зберігається лише хеш

  const replies: string[] = [];
  const hook = (database: ReturnType<typeof mockDb>, secret: string) =>
    handle((x) => handleTelegramWebhook(x, { db: database, secret: "s3", now: () => NOW, telegram: (_c, t) => { replies.push(t); return Promise.resolve(true); } }))(
      req("POST", "http://x/v1-telegram-webhook", { message: { chat: { id: 777, type: "private" }, text: "/start CODE_abcdefghijklmnop" } }, { "X-Telegram-Bot-Api-Secret-Token": secret }),
    );
  assertEquals((await hook(db(), "wrong")).status, 401);

  const d2 = db({ "telegram_link_codes.select": { data: { user_id: PETRO, expires_at: "2026-11-20T10:10:00Z" }, error: null } });
  const ok = await (await hook(d2, "s3")).json();
  assertEquals(ok.data.linked, true);
  const up = d2.calls.find((c) => c.key === "guardian_telegram.upsert")!.args[0] as { user_id: string; chat_id: number };
  assertEquals([up.user_id, up.chat_id], [PETRO, 777]);

  const d3 = db({ "telegram_link_codes.select": { data: { user_id: PETRO, expires_at: "2026-11-20T09:00:00Z" }, error: null } });
  assertEquals((await (await hook(d3, "s3")).json()).data.linked, false);
});

Deno.test("v1-guardian ?hike: SOS триває не перший день — у тексті для 112 є дата", async () => {
  const d = db({
    "hikes.select": {
      data: hike({ status: "sos", sos_at: "2026-11-18T13:30:00Z", expected_return: "2026-11-18T14:00:00Z", last_at: "2026-11-18T13:00:00Z" }),
      error: null,
    },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "hike_points.select": { data: [], error: null },
  });
  const { data } = await (await run(d, req("GET", `${URL}?hike=${HIKE}`), PETRO)).json();
  assertEquals(data.hike.rescue.at_label, "Останнє місце о 18.11 15:00");
  assert(data.hike.rescue.sms_text.includes("о 18.11 15:00"), data.hike.rescue.sms_text);
  assert(data.hike.rescue.sms_text.includes("повернутися о 18.11 16:00"), data.hike.rescue.sms_text);
});

Deno.test("guardianMessage: жодних координат у текстах Наглядачу; validatePoints сортує й відкидає точки до старту", () => {
  for (const ev of ["start", "alert", "sos", "sos_cancel", "ok", "extend", "finish", "autoclose"] as const) {
    const m = guardianMessage(ev, "@Олена", "2026-11-20T14:00:00Z");
    assert(!COORDS.test(m.body), m.body);
  }
  const pts = validatePoints([
    { lat: 1, lng: 1, t: "2026-11-20T09:50:00Z", acc: 5 },
    { lat: 2, lng: 2, t: "2026-11-20T09:40:00Z" },
    { lat: 3, lng: 3, t: "2026-11-20T10:01:00Z" },
    { lat: 4, lng: 4, t: "2026-11-20T08:00:00Z" }, // до старту
  ], new Date("2026-11-20T09:00:00Z"));
  assertEquals(pts.map((p) => p.lat), [2, 1, 3]);
});

Deno.test("v1-guardian SOS: збій сервісів — повтор людини одразу пробує знову, прийняте не дублюється", async () => {
  const queue = outbox("sos");
  let online = false;
  const sent: string[] = [];
  const d = db({
    ...queue.results,
    "hikes.select": { data: hike({ status: "sos", sos_at: NOW.toISOString() }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const sos = async () => {
    const res = await handle((x) => handleGuardian(x, {
      db: d, verify: verifyAs(OLENA), now: () => NOW,
      send: (t) => { if (online) sent.push(t); return Promise.resolve({ ok: online }); },
    }))(req("POST", URL, { action: "sos", hike_id: HIKE, sos_revision: 0 }));
    return (await res.json()).data.hike.sos_dispatch;
  };
  assertEquals(await sos(), "unconfirmed");
  assertEquals(queue.rows.map((r) => r.status), ["pending", "pending"]);
  online = true;
  assertEquals(await sos(), "provider_accepted");
  assertEquals(await sos(), "provider_accepted");
  assertEquals(sent, ["tok-2222"]);
});

Deno.test("v1-guardian-tick: тривога йде з черги, навіть коли сам розклад повернув помилку", async () => {
  const sent: Sent = [];
  const d = db({ ...outbox("alert").results, "rpc.hike_tick": { data: null, error: { message: "boom" } } });
  const res = await handle((x) => handleGuardianTick(x, {
    db: d, serviceKey: "svc", now: () => NOW,
    send: (token, msg, urgent) => { sent.push({ token, msg, urgent }); return Promise.resolve({ ok: true }); },
  }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  assertEquals(res.status, 500);
  assertEquals(sent.map((s) => [s.token, s.msg.data.type, s.urgent]), [["tok-2222", "hike_alert", true]]);
});

Deno.test("v1-guardian resign під час походу: власник одразу дізнається, що Наглядача немає", async () => {
  const sent: Sent = [];
  const d = db({ ...outbox("guardian_left", { recipient: OLENA }).results, "hikes.select": { data: hike(), error: null } });
  const res = await run(d, req("POST", URL, { action: "resign", user_id: OLENA }), PETRO, { sent });
  assertEquals(res.status, 200);
  assertEquals(sent[0].token, "tok-1111");
  assertEquals(sent[0].msg.data, { type: "hike_guardian_left", hike_id: HIKE });
  assert(!COORDS.test(sent[0].msg.body));

  const mine = db({
    "guardian_links.select": { data: [], error: null },
    "hike_guardians.select": { data: [], error: null },
    "hikes.select": (c) => ({ data: filter(c, "owner_id") ? hike() : [], error: null }),
    "guardian_telegram.select": { data: null, error: null },
  });
  assertEquals((await (await run(mine, req("GET", URL))).json()).data.hike.guardian_missing, true);
});

Deno.test("clockOffset: годинник телефону поспішає — пакет зсувається; зсув походу сталий, доки годинник не змінили", () => {
  const at = (min: number) => NOW.getTime() + min * 60000;
  const iso = (min: number) => new Date(at(min)).toISOString();
  const off = clockOffset(at(5), NOW, null, null);
  const pts = validatePoints([{ lat: 1, lng: 1, t: iso(3) }, { lat: 2, lng: 2, t: iso(5) }], new Date(at(-60)), off);
  assertEquals(pts.map((p) => p.recorded_at), [iso(-2), iso(0)]);
  assertEquals(validatePoints([], new Date(at(-60)), 0), []);

  // з віком точки: поспішає, відстає, точний
  assertEquals([clockOffset(at(10), NOW, 0, null), clockOffset(at(-30), NOW, 60, null), clockOffset(at(-40), NOW, 2405, null)], [600, -1740, 0]);
  // відомий зсув не «пливе» від затримки мережі, але змінений годинник помічаємо
  assertEquals([clockOffset(at(10), NOW, 30, 600), clockOffset(at(0), NOW, 0, 600), clockOffset(at(70), NOW, 0, 600)], [600, 0, 4200]);
  // стара версія: пакет, що запізнився, — той самий зсув; виправлений годинник — без зсуву
  assertEquals([clockOffset(at(5), NOW, null, 3600, true), clockOffset(at(0), NOW, null, 3600, true), clockOffset(at(-50), NOW, null, 0, true)], [3600, 0, 0]);
  // нова версія шле давній хвіст треку без віку — зсув той самий
  assertEquals(clockOffset(at(0), NOW, null, 3600), 3600);
});

Deno.test("v1-guardian ?hike: довгий трек читається сторінками до найсвіжішої точки", async () => {
  const all = Array.from({ length: 1500 }, (_, i) => ({
    lat: 50, lng: 28, accuracy: 5, low_accuracy: false, recorded_at: new Date(Date.parse("2026-11-20T07:00:00Z") + i * 1000).toISOString(),
  }));
  const d = db({
    "hikes.select": { data: hike(), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "hike_points.select": (c) => {
      const after = filter(c, "recorded_at>") as string | undefined;
      return { data: all.filter((p) => !after || p.recorded_at > after).slice(0, 1000), error: null };
    },
  });
  const { data } = await (await run(d, req("GET", `${URL}?hike=${HIKE}`), PETRO)).json();
  assertEquals(data.hike.track.length, 1500);
  assertEquals(data.hike.track[1499].t, all[1499].recorded_at);
});

Deno.test("v1-guardian огляд: у Наглядача немає каналу для тривог — власник про це знає", async () => {
  const links: Results = {
    "guardian_links.select": (c) => ({
      data: filter(c, "owner_id") === OLENA
        ? [{ guardian_id: PETRO, status: "accepted", created_at: "" }, { guardian_id: IRA, status: "pending", created_at: "" }]
        : [],
      error: null,
    }),
  };
  const guardians = async (extra: Results) =>
    (await (await run(db({ ...links, ...extra }), req("GET", URL))).json()).data;

  const none = await guardians({ "push_devices.select": { data: [], error: null }, "guardian_telegram.select": { data: [], error: null } });
  assertEquals(none.guardians[0].alerts_ready, false);
  assert(none.guardians[0].alerts_label.includes("Тривога не дійде"));
  // хто ще не погодився — без висновків про його телефон
  assertEquals(none.guardians[1].alerts_ready, null);
  assertEquals(none.my_alerts, null);

  const phone = await guardians({ "push_devices.select": { data: [{ user_id: PETRO }], error: null }, "guardian_telegram.select": { data: [], error: null } });
  assertEquals([phone.guardians[0].alerts_ready, phone.guardians[0].alerts_label], [true, null]);
  const tg = await guardians({
    "push_devices.select": { data: [], error: null },
    "guardian_telegram.select": (c) => ({ data: Array.isArray(filter(c, "user_id")) ? [{ user_id: PETRO }] : null, error: null }),
  });
  assertEquals(tg.guardians[0].alerts_ready, true);

  // не дізналися — не лякаємо, але й огляд працює
  const unknown = await guardians({ "push_devices.select": { data: null, error: { message: "x" } } });
  assertEquals([unknown.guardians[0].alerts_ready, unknown.guardians[0].alerts_label], [null, null]);
});

Deno.test("v1-guardian огляд: я Наглядач без сповіщень — попередження й «Перевірити сповіщення»", async () => {
  const d = db({
    "guardian_links.select": (c) => ({ data: filter(c, "guardian_id") === PETRO ? [{ owner_id: OLENA, status: "accepted", created_at: "" }] : [], error: null }),
    "push_devices.select": { data: [], error: null },
  });
  const { data } = await (await run(d, req("GET", URL), PETRO)).json();
  assertEquals(data.my_alerts.ready, false);
  assertEquals(data.my_alerts.actions[0].id, "test_alert");
});

Deno.test("v1-guardian test_alert: пробна тривога лише собі; немає каналу → 409", async () => {
  const sent: Sent = [];
  const res = await run(db(), req("POST", URL, { action: "test_alert" }), PETRO, { sent });
  assertEquals(res.status, 200);
  assertEquals(sent.map((s) => [s.token, s.urgent, s.msg.data?.type]), [["tok-2222", true, "guardian_test"]]);

  const off = await run(db({ "rpc.push_tokens_of": { data: [], error: null } }), req("POST", URL, { action: "test_alert" }), PETRO);
  assertEquals(off.status, 409);
  assertEquals((await off.json()).error, "alerts_unreachable");
});

Deno.test("v1-guardian огляд: сповіщення вимкнені на сервері — не звинувачуємо друга", async () => {
  const d = db({ "guardian_links.select": (c) => ({ data: filter(c, "owner_id") === OLENA ? [{ guardian_id: PETRO, status: "accepted", created_at: "" }] : [], error: null }) });
  const bare = (r: Request) => handle((x) => handleGuardian(x, { db: d, verify: verifyAs(OLENA), now: () => NOW }))(r);
  const { data } = await (await bare(req("GET", URL))).json();
  assertEquals(data.guardians[0].alerts_label, "Тривога не дійде: сервіс сповіщень зараз не працює");
  assertEquals((await bare(req("POST", URL, { action: "test_alert" }))).status, 503);
});


Deno.test("v1-guardian: one Guardian works even if entitlement lookup is unavailable", async () => {
  const d = db({
    "hikes.select": { data: null, error: null },
    "guardian_links.select": { data: [{ guardian_id: PETRO, status: "accepted" }], error: null },
    "rpc.hike_start": { data: hike(), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const body = { action: "start", expected_return: "2026-11-20T15:00:00Z", client_id: "c1",
    route: [{ lat: 50.4, lng: 28.6 }], guardian_ids: [PETRO] };
  let lookedUp = false;
  const res = await run(d, req("POST", URL, body), OLENA, { proLookup: () => {
    lookedUp = true; return Promise.reject(new Error("billing unavailable"));
  } });
  assertEquals(res.status, 200);
  assertEquals(lookedUp, false);
});

Deno.test("guardian tick: queue storage failure is observable without private provider details", async () => {
  const privateMarker = "synthetic-private-provider-detail";
  const logs: string[] = [];
  const previous = console.error;
  console.error = (...args: unknown[]) => logs.push(JSON.stringify(args));
  try {
    const d = db({
      "rpc.guardian_outbox_take": { data: null, error: { message: privateMarker, code: "53300" } },
      "rpc.hike_tick": { data: [{ hike_id: HIKE, kind: "check", owner_id: OLENA }], error: null },
    });
    const sent: Sent = [];
    const response = await handle((x) => handleGuardianTick(x, {
      db: d, serviceKey: "svc", now: () => NOW,
      send: (token, msg, urgent) => {
        sent.push({ token, msg, urgent });
        return Promise.resolve({ ok: true });
      },
    }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
    assertEquals(response.status, 200);
    // Питання власнику лишилося в черзі: наступна хвилина спробує знову.
    assertEquals(sent.length, 0);
    assertEquals((await response.json()).data.outbox, {
      claimed: 0, accepted: 0, not_accepted: 0, claim_failed: true, result_failures: 0,
    });
    assert(logs.join(" ").includes("53300"));
    assert(!logs.join(" ").includes(privateMarker));
  } finally {
    console.error = previous;
  }
});

Deno.test("guardian tick: one outbox result failure does not stop other alerts or check events", async () => {
  const queue = outbox("sos", { prompts: [["check", OLENA]] });
  const attempted: number[] = [];
  const sent: Sent = [];
  const d = db({
    ...queue.results,
    "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null },
    "rpc.hike_tick": { data: [{ hike_id: HIKE, kind: "check", owner_id: OLENA }], error: null },
    "rpc.guardian_outbox_result": (call) => {
      const id = (call.args[0] as { p_id: number }).p_id;
      attempted.push(id);
      if (id === 1) throw new Error("synthetic storage outage");
      return { data: null, error: null };
    },
  });
  const response = await handle((x) => handleGuardianTick(x, {
    db: d, serviceKey: "svc", now: () => NOW,
    send: (token, msg, urgent) => {
      sent.push({ token, msg, urgent });
      return Promise.resolve({ ok: true });
    },
    telegram: () => Promise.resolve(true),
  }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  assertEquals(response.status, 200);
  assertEquals(attempted.sort(), [1, 2, 3]);
  assertEquals(sent.map((s) => s.msg.data.type), ["hike_sos", "hike_check"]);
  assertEquals((await response.json()).data.outbox, {
    claimed: 3, accepted: 3, not_accepted: 0, claim_failed: false, result_failures: 1,
  });
});

Deno.test("guardian tick: database error keeps generic diagnostic only", async () => {
  const logs: string[] = [];
  const previous = console.error;
  console.error = (...args: unknown[]) => logs.push(JSON.stringify(args));
  try {
    const result = await handle((x) => handleGuardianTick(x, {
      db: db({ "rpc.hike_tick": { data: null, error: { message: "synthetic-sensitive-detail" } } }),
      serviceKey: "svc", now: () => NOW,
    }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
    assertEquals(result.status, 500);
    assert(logs.join(" ").includes("hike_tick"));
    assert(!logs.join(" ").includes("synthetic-sensitive-detail"));
  } finally {
    console.error = previous;
  }
});

Deno.test("guardian tick: a rejected scheduler RPC still drains existing alert queue", async () => {
  const queue = outbox("alert");
  const sent: Sent = [];
  const d = db({
    ...queue.results,
    "rpc.hike_tick": () => { throw new Error("synthetic scheduler transport failure"); },
  });
  const response = await handle((x) => handleGuardianTick(x, {
    db: d, serviceKey: "svc", now: () => NOW,
    send: (token, msg, urgent) => {
      sent.push({ token, msg, urgent });
      return Promise.resolve({ ok: true });
    },
  }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  assertEquals(response.status, 500);
  assertEquals(sent.map((s) => s.msg.data.type), ["hike_alert"]);
  assertEquals(queue.rows.find((r) => r.channel === "push")?.status, "sent");
});

Deno.test("guardian tick: claim and result failures retain safe cause only", async () => {
  const logs: unknown[][] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => logs.push(args);
  const marker = "synthetic-private https://example.test/token 50.12345,30.12345";
  try {
    for (const cause of [
      { code: "42703", message: marker, details: marker, hint: marker },
      Object.assign(new TypeError(marker), { code: "PGRST301" }),
    ]) {
      const result = await handle((x) => handleGuardianTick(x, {
        db: db({ "rpc.hike_tick": { data: [], error: null }, "rpc.guardian_outbox_take": () => {
          if (cause instanceof TypeError) throw cause;
          return { data: null, error: cause };
        } }), serviceKey: "svc", now: () => NOW,
      }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
      assertEquals(result.status, 200);
      assertEquals((await result.json()).data.outbox.claim_failed, true);
    }
    const queue = outbox("sos");
    const response = await handle((x) => handleGuardianTick(x, {
      db: db({
        ...queue.results, "rpc.hike_tick": { data: [], error: null },
        "rpc.guardian_outbox_result": (call) => {
          if ((call.args[0] as { p_id: number }).p_id === 1) return { data: null, error: { code: "22P02", message: marker } };
          throw Object.assign(new RangeError(marker), { code: "P0001" });
        },
      }), serviceKey: "svc", now: () => NOW,
      send: () => Promise.resolve({ ok: true }),
    }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
    assertEquals(response.status, 200);
    assertEquals((await response.json()).data.outbox.result_failures, 2);
  } finally {
    console.error = original;
  }
  const serialized = JSON.stringify(logs);
  for (const [event, code] of [
    ["outbox claim failed", "42703"], ["outbox claim failed", "PGRST301"],
    ["outbox result failed", "22P02"], ["outbox result failed", "P0001"],
  ]) {
    assert(logs.some((entry) => String(entry[0]).includes(event) && (entry[1] as { code?: string })?.code === code));
  }
  assert(serialized.includes("TypeError"));
  assert(serialized.includes("RangeError"));
  for (const value of ["synthetic-private", "https://", "50.12345", "30.12345", "token"]) assert(!serialized.includes(value));
});

Deno.test("v1-guardian-tick: «Все добре?» не прийнято сервісом — наступна хвилина питає знову, прийняте не дублюється", async () => {
  const queue = outbox("check", { recipient: OLENA });
  let online = false;
  let first = true;
  const sent: Sent = [];
  const tick = () => {
    // Розклад віддає подію один раз; повтор тримається лише на черзі.
    const events = first ? [{ hike_id: HIKE, kind: "check", owner_id: OLENA }] : [];
    first = false;
    return handle((x) => handleGuardianTick(x, {
      db: db({ ...queue.results, "rpc.hike_tick": { data: events, error: null } }), serviceKey: "svc", now: () => NOW,
      send: (token, msg, urgent) => {
        if (online) sent.push({ token, msg, urgent });
        return Promise.resolve({ ok: online });
      },
    }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
  };
  assertEquals((await tick()).status, 200);
  assertEquals(sent.length, 0);
  online = true;
  await tick();
  await tick();
  assertEquals(sent.map((s) => [s.token, s.msg.title, s.msg.data, s.urgent]), [
    ["tok-1111", "Все добре?", { type: "hike_check", hike_id: HIKE }, true],
  ]);
});

/** Похід у пам'яті: місце, номер пакета й дублі точок — за тими самими правилами, що й hike_track_apply у базі. */
function liveHike(start: Partial<HikeRow> = {}) {
  const h = { ...hike({ last_lat: null, last_lng: null, last_accuracy: null, last_at: null }), ...start } as HikeRow & Record<string, unknown>;
  const points: Array<Record<string, unknown>> = [];
  const d = db({
    "hikes.select": () => ({ data: { ...h }, error: null }),
    "rpc.hike_track_apply": (c) => {
      const p = c.args[0] as Record<string, never>;
      const moved = p.p_at !== null && (!h.last_at || new Date(p.p_at) > new Date(h.last_at));
      const newer = p.p_seq === null ? p.p_at === null || moved : h.track_seq == null || p.p_seq > h.track_seq;
      if (moved) Object.assign(h, { last_lat: p.p_lat, last_lng: p.p_lng, last_accuracy: p.p_accuracy, last_at: p.p_at });
      if (newer) Object.assign(h, { track_seq: p.p_seq ?? h.track_seq, clock_offset_s: p.p_offset ?? h.clock_offset_s, battery: p.p_battery ?? h.battery });
      return { data: [{ ...h }], error: null };
    },
    "hike_points.upsert": (c) => {
      for (const p of c.args[0] as Array<Record<string, unknown>>) if (!points.some((x) => x.recorded_at === p.recorded_at)) points.push(p);
      return { data: null, error: null };
    },
    "hike_points.select": (c) => ({ data: points.filter((p) => p.recorded_at === filter(c, "recorded_at") && p.lat === filter(c, "lat") && p.lng === filter(c, "lng")), error: null }),
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  /** [min] — хвилина на сервері (від 12:00), коли пакет дійшов. */
  const send = async (min: number, extra: Record<string, unknown>) => {
    const res = await handle((x) => handleGuardian(x, { db: d, verify: verifyAs(OLENA), now: () => new Date(Date.parse("2026-11-20T12:00:00Z") + min * 60000) }))(
      req("POST", URL, { action: "track", hike_id: HIKE, ...extra }),
    );
    assertEquals(res.status, 200);
    return (await res.json()).data.hike;
  };
  return { h, points, send, place: () => [h.last_lat, h.last_at] };
}
const fix = (lat: number, t: string) => ({ lat, lng: 28.62, t: `2026-11-20T${t}:00Z`, acc: 9 });

Deno.test("v1-guardian track: той самий пакет удруге не робить місце свіжим", async () => {
  const l = liveHike();
  const at = (t: string, age_s = 5) => ({ ...fix(50.5, t), t: `2026-11-20T${t}Z`, age_s });
  const here = at("11:59:55");
  await l.send(0, { seq: 1, points: [fix(50.4, "11:59")], newest_age_s: 60, here });
  assertEquals(l.place(), [50.5, "2026-11-20T11:59:55.000Z"]);
  const view = await l.send(5, { seq: 1, points: [fix(50.4, "11:59")], newest_age_s: 60, here });
  assertEquals([...l.place(), l.points.length, view.track_seq], [50.5, "2026-11-20T11:59:55.000Z", 1, 1]);
  // людина стоїть, телефон виміряв знову — це вже інший пакет, і місце свіже
  await l.send(6, { seq: 2, points: [], here: at("12:05:55") });
  assertEquals(l.place(), [50.5, "2026-11-20T12:05:55.000Z"]);
  // пішла далі, а старий пакет дійшов знову
  await l.send(8, { seq: 3, points: [fix(50.6, "12:08")], newest_age_s: 0 });
  await l.send(9, { seq: 2, points: [], here: at("12:05:55") });
  assertEquals(l.place(), [50.6, "2026-11-20T12:08:00.000Z"]);
  // «я тут» без номера від повтору не відрізнити — не враховуємо
  await l.send(20, { points: [], here });
  assertEquals(l.place()[0], 50.6);
});

Deno.test("v1-guardian track: той самий вимір під новим номером не робить місце свіжим; час виміру, а не доставки", async () => {
  const l = liveHike();
  const here = (age_s: number, t = "12:00:00") => ({ lat: 50.5, lng: 28.62, t: `2026-11-20T${t}Z`, acc: 8, age_s });
  await l.send(0, { seq: 1, here: here(0) });
  // відповідь загубилась, GPS мовчить — телефон шле той самий вимір далі, вік росте
  for (const min of [1, 5, 30]) {
    await l.send(min, { seq: 1 + min, here: here(min * 60) });
    assertEquals([...l.place(), l.h.track_seq], [50.5, "2026-11-20T12:00:00.000Z", 1 + min]);
  }
  // пакет ішов півтори хвилини
  await l.send(41.5, { seq: 50, here: here(0, "12:40:00") });
  assertEquals(l.place()[1], "2026-11-20T12:40:00.000Z");
  // застосунок перезапустили: місця ще немає, точки — вже записані
  await l.send(45, { seq: 60, points: [fix(50.4, "12:10")] });
  assertEquals(l.place(), [50.5, "2026-11-20T12:40:00.000Z"]);
  // без часу виміру чи з майбутнього — не місце
  await l.send(46, { seq: 61, here: { lat: 51, lng: 28.62, acc: 8, age_s: 0 } });
  await l.send(46, { seq: 20, here: { ...here(0, "13:30:00"), lat: 51 } });
  assertEquals([l.place()[0], l.h.track_seq], [50.5, 61]);
});

Deno.test("v1-guardian track: телефон поспішає, людина сидить — свіжі виміри без точок треку", async () => {
  const l = liveHike();
  const here = (t: string) => ({ lat: 50.5, lng: 28.62, t: `2026-11-20T${t}Z`, acc: 8, age_s: 0 });
  await l.send(0, { seq: 1, here: here("13:00:00") });
  await l.send(10, { seq: 2, here: here("13:10:00") });
  assertEquals([...l.place(), l.h.clock_offset_s], [50.5, "2026-11-20T12:10:00.000Z", 3600]);
  await l.send(25, { seq: 1, here: here("13:00:00") });
  assertEquals(l.place()[1], "2026-11-20T12:10:00.000Z");
});

Deno.test("v1-guardian track: новіший вимір у пакеті з меншим номером — місце новіше, відповідь — стан бази", async () => {
  for (const order of [[0, 1], [1, 0]]) {
    const l = liveHike();
    const packets = [{ seq: 2, points: [fix(50.1, "11:58")], newest_age_s: 120, battery: 40 }, { seq: 1, points: [fix(50.2, "11:59")], newest_age_s: 60, battery: 90 }];
    await Promise.all(order.map((i) => l.send(0, packets[i])));
    assertEquals([...l.place(), l.h.track_seq, l.h.battery], [50.2, "2026-11-20T11:59:00.000Z", 2, 40]);
    const view = await l.send(1, packets[1]);
    assertEquals([view.track_seq, l.h.battery], [2, 40]);
  }
});

Deno.test("v1-guardian track: годинник телефону зміщений — офлайн, повтор і виправлення годинника", async () => {
  const l = liveHike();
  // телефон поспішає на годину
  await l.send(0, { seq: 1, points: [fix(50.4, "13:00")], newest_age_s: 0 });
  await l.send(3, { seq: 2, points: [fix(50.5, "13:03")], newest_age_s: 0 });
  assertEquals(l.place(), [50.5, "2026-11-20T12:03:00.000Z"]);
  // 20 хвилин без мережі: час виміру, а не доставки; відповідь загубилась — той самий час під новим номером
  await l.send(30, { seq: 3, points: [fix(50.6, "13:10")], newest_age_s: 1200 });
  await l.send(40, { seq: 4, points: [fix(50.6, "13:10")], newest_age_s: 1800 });
  assertEquals([...l.place(), l.points.length], [50.6, "2026-11-20T12:10:00.000Z", 3]);
  // годинник виправили
  await l.send(50, { seq: 5, points: [fix(50.7, "12:50")], newest_age_s: 0 });
  assertEquals(l.place(), [50.7, "2026-11-20T12:50:00.000Z"]);
});

Deno.test("v1-guardian track: годинник перевели назад — той самий вимір із хибним віком не стає свіжим", async () => {
  const l = liveHike();
  const here = (age_s: number) => ({ lat: 50.5, lng: 28.62, t: "2026-11-20T12:00:00Z", acc: 8, age_s });
  await l.send(0, { seq: 1, here: here(0) });
  // GPS мовчить, годинник перевели на 10 хв назад: телефон каже «вимір зроблено 5 хв тому», хоча минуло 15
  await l.send(15, { seq: 2, here: here(300) });
  assertEquals([...l.place(), l.h.clock_offset_s], [50.5, "2026-11-20T12:00:00.000Z", 0]);
  // те саме з точкою треку, на яку не дійшла відповідь
  await l.send(16, { seq: 3, points: [fix(50.6, "12:16")], newest_age_s: 0 });
  await l.send(40, { seq: 4, points: [fix(50.6, "12:16")], newest_age_s: 840 });
  assertEquals([...l.place(), l.points.length], [50.6, "2026-11-20T12:16:00.000Z", 1]);
  // новий вимір за новим годинником — одразу свіжий
  await l.send(41, { seq: 5, here: { ...here(0), lat: 50.7, t: "2026-11-20T12:31:00Z" } });
  assertEquals(l.place(), [50.7, "2026-11-20T12:41:00.000Z"]);
});

Deno.test("v1-guardian track: у пакеті точки до й після переведення годинника — місце за останньою", async () => {
  const l = liveHike();
  // годинник поспішав на годину; після 12:05 його виправили, і застосунок перезапустили
  const points = [fix(50.1, "13:00"), fix(50.2, "13:05"), fix(50.3, "12:07"), fix(50.4, "12:10")];
  await l.send(10, { seq: 1, points, newest_age_s: 0 });
  assertEquals([...l.place(), l.h.clock_offset_s], [50.4, "2026-11-20T12:10:00.000Z", 0]);
  const order = [...l.points].sort((a, b) => String(a.recorded_at).localeCompare(String(b.recorded_at)));
  assertEquals(order.map((p) => p.lat), [50.1, 50.2, 50.3, 50.4]);
  assert(l.points.every((p) => String(p.recorded_at) <= "2026-11-20T12:10:00.000Z"), "немає точок із майбутнього");
  await l.send(12, { seq: 2, points, newest_age_s: 120 });
  assertEquals([l.place()[1], l.points.length], ["2026-11-20T12:10:00.000Z", 4]);
});

Deno.test("v1-guardian track: годинник перевели, застосунок перезапустили — давні точки зберігають первісний час", async () => {
  const l = liveHike();
  const times = () => l.points.map((p) => [p.lat, p.recorded_at]);
  // телефон поспішає на годину
  await l.send(0, { seq: 1, points: [fix(50.1, "13:00")], newest_age_s: 0 });
  // офлайн: точка до перезапуску й нова — після того, як годинник виправили
  const points = [fix(50.2, "13:10"), fix(50.3, "12:15")];
  await l.send(15, { seq: 2, points, newest_age_s: 0 });
  const saved = [[50.1, "2026-11-20T12:00:00.000Z"], [50.2, "2026-11-20T12:10:00.000Z"], [50.3, "2026-11-20T12:15:00.000Z"]];
  assertEquals(times(), saved);
  // відповідь загубилась: ті самі точки, а за ними — нова
  await l.send(20, { seq: 3, points, newest_age_s: 300 });
  await l.send(25, { seq: 4, points: [...points, fix(50.4, "12:25")], newest_age_s: 0 });
  assertEquals(times(), [...saved, [50.4, "2026-11-20T12:25:00.000Z"]]);
  assertEquals(l.place(), [50.4, "2026-11-20T12:25:00.000Z"]);
});

Deno.test("v1-guardian track: скільки минуло від точок, невідомо — не показуємо їх щойно отриманими", async () => {
  const l = liveHike({ started_at: "2026-11-20T11:30:00Z" });
  // телефон поспішає на годину, його перезавантажили, а сервер цього годинника ще не знає
  await l.send(40, { seq: 1, points: [fix(50.1, "13:00"), fix(50.2, "13:05")] });
  assertEquals(l.place(), [50.2, "2026-11-20T11:35:00.000Z"]);
  assertEquals(l.points.length, 2);
  // новий вимір — свіжий одразу
  await l.send(41, { seq: 2, points: [fix(50.3, "13:41")], newest_age_s: 0 });
  assertEquals(l.place(), [50.3, "2026-11-20T12:41:00.000Z"]);
  // вік відомий — і точний час теж
  const k = liveHike({ started_at: "2026-11-20T11:30:00Z" });
  await k.send(40, { seq: 1, points: [fix(50.1, "13:00"), fix(50.2, "13:05")], newest_age_s: 2100 });
  assertEquals(k.place(), [50.2, "2026-11-20T12:05:00.000Z"]);
});

Deno.test("v1-guardian track: стара версія застосунку (без номера й віку) — повтор не повертає старого місця", async () => {
  const l = liveHike();
  const A = { points: [fix(50.4, "13:00")] }, B = { points: [fix(50.5, "13:03")] };
  await l.send(0, A);
  await l.send(3, B);
  await l.send(5, A);
  await l.send(63, B); // годинник сервера дійшов до часу телефону
  assertEquals([...l.place(), l.points.length], [50.5, "2026-11-20T12:03:00.000Z", 2]);
  // стоїть на місці, але вимір новий — місце свіже
  await l.send(64, { points: [fix(50.5, "14:04")] });
  assertEquals(l.place(), [50.5, "2026-11-20T13:04:00.000Z"]);
  // годинник телефону виправили — місце не застигає на годину
  await l.send(70, { points: [fix(50.6, "13:10")] });
  assertEquals(l.place(), [50.6, "2026-11-20T13:10:00.000Z"]);
  // і після цього давній пакет місця не повертає
  await l.send(75, A);
  assertEquals(l.place(), [50.6, "2026-11-20T13:10:00.000Z"]);
});

Deno.test("v1-guardian track: стара версія — годинник виправили, а людина повернулась на те саме місце", async () => {
  const l = liveHike();
  await l.send(0, { points: [fix(50.4, "13:00")] });
  await l.send(10, { points: [fix(50.5, "13:10")] });
  await l.send(30, { points: [fix(50.4, "12:30")] });
  assertEquals([...l.place(), l.points.length], [50.4, "2026-11-20T12:30:00.000Z", 3]);
});

Deno.test("v1-guardian track: два пакети одночасно — лишається новіший, у будь-якому порядку", async () => {
  for (const order of [[1, 2], [2, 1]]) {
    const l = liveHike();
    await Promise.all(order.map((seq) => l.send(seq, { seq, points: [fix(50 + seq / 10, `12:0${seq}`)], newest_age_s: 0 })));
    assertEquals([l.place()[0], l.h.track_seq, l.points.length], [50.2, 2, 2]);
  }
});

Deno.test("v1-guardian test_alert: перевіряється саме цей телефон; чужий токен не приймається", async () => {
  const two = { "rpc.push_tokens_of": { data: ["phone-new", "tablet-old"], error: null } };
  const sent: Sent = [];
  const res = await run(db(two), req("POST", URL, { action: "test_alert", token: "tablet-old" }), PETRO, { sent });
  assertEquals(res.status, 200);
  assertEquals(sent.map((s) => s.token), ["tablet-old"]);

  const none: Sent = [];
  const foreign = await run(db(two), req("POST", URL, { action: "test_alert", token: "someone-else" }), PETRO, { sent: none });
  assertEquals([foreign.status, none.length], [409, 0]);

  // Дійшло лише в Telegram — так і кажемо, а не «надіслано».
  const tg = db({ ...two, "guardian_telegram.select": { data: [{ user_id: PETRO, chat_id: 777 }], error: null } });
  const { data } = await (await run(tg, req("POST", URL, { action: "test_alert", token: "someone-else" }), PETRO)).json();
  assertEquals([data.push, data.telegram], [false, true]);
  assert(data.done_label.startsWith("На цей телефон надіслати не вдалося"));
});

Deno.test("kyivWhen: той самий день іншого року — з роком", () => {
  assertEquals(kyivWhen("2025-11-20T10:00:00Z", NOW), "20.11.2025 12:00");
  assertEquals(kyivWhen("2026-11-20T08:00:00Z", NOW), "10:00");
  assertEquals(kyivWhen("2026-12-31T22:30:00Z", new Date("2026-12-31T21:30:00Z")), "01.01.2027 00:30");
});

Deno.test("v1-guardian start: два однакові запити одночасно — той самий похід, а не «вже триває»", async () => {
  let reads = 0;
  const d = db({
    // Під час першої перевірки походу ще немає; його створює паралельний запит.
    "hikes.select": () => ({ data: reads++ === 0 ? null : hike({ client_id: "c1" }), error: null }),
    "guardian_links.select": { data: [{ guardian_id: PETRO, status: "accepted" }], error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
    "rpc.hike_start": { data: null, error: { code: "23505", message: "dup" } },
  });
  const start = (client_id: string) => {
    reads = 0;
    return run(d, req("POST", URL, { action: "start", client_id, expected_return: "2026-11-20T15:00:00Z", route: [{ lat: 50.4, lng: 28.6 }], guardian_ids: [PETRO] }));
  };
  const same = await start("c1");
  assertEquals(same.status, 200);
  assertEquals((await same.json()).data.hike.client_id, "c1");
  assertEquals((await start("c2")).status, 409);
});

Deno.test("guardian tick: SOS скасували, поки рядок чекав, — не надсилаємо; стан невідомий — надсилаємо", async () => {
  const tick = async (extra: (q: ReturnType<typeof outbox>) => Results) => {
    const queue = outbox("sos");
    const sent: Sent = [];
    await handle((x) => handleGuardianTick(x, {
      db: db({ ...queue.results, "rpc.hike_tick": { data: [], error: null }, ...extra(queue) }), serviceKey: "svc", now: () => NOW,
      send: (token, msg, urgent) => {
        sent.push({ token, msg, urgent });
        return Promise.resolve({ ok: true });
      },
    }))(req("POST", "http://x/v1-guardian-tick", {}, { Authorization: "Bearer svc" }));
    return sent.length;
  };
  assertEquals(await tick((q) => ({ "guardian_outbox.select": { data: q.rows.map((r) => ({ id: r.id, status: "cancelled" })), error: null } })), 0);
  assertEquals(await tick((q) => ({ "guardian_outbox.select": { data: q.rows.map((r) => ({ id: r.id, status: "sent" })), error: null } })), 0);
  assertEquals(await tick(() => ({ "guardian_outbox.select": { data: [], error: null } })), 0);
  // скасували, доки шукали телефон Наглядача, — перевірка йде після цього
  assertEquals(await tick((q) => ({
    "rpc.push_tokens_of": () => {
      q.rows.forEach((r) => r.status = "cancelled");
      return { data: ["tok"], error: null };
    },
  })), 0);
  // рядок уже забрала наступна спроба — надсилає вона
  assertEquals(await tick((q) => ({ "guardian_outbox.select": { data: q.rows.map((r) => ({ id: r.id, status: "pending", attempts: 2 })), error: null } })), 0);
  assertEquals(await tick(() => ({ "guardian_outbox.select": { data: null, error: { code: "57014" } } })), 1);
  assertEquals(await tick(() => ({ "guardian_outbox.select": () => { throw new TypeError("network"); } })), 1);
});

Deno.test("v1-guardian start: повтор за той самий client_id — той самий похід, навіть коли час повернення вже минув", async () => {
  const d = db({ "hikes.select": { data: hike({ expected_return: "2026-11-20T09:30:00Z" }), error: null }, "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null } });
  const again = { action: "start", client_id: "c1", route: [{ lat: 50.4, lng: 28.6 }], expected_return: "2026-11-20T09:30:00Z", guardian_ids: [PETRO] };
  const res = await run(d, req("POST", URL, again));
  assertEquals([res.status, (await res.json()).data.hike.id], [200, HIKE]);
  assertEquals(d.calls.some((c) => c.key === "rpc.hike_start"), false);
  const other = await run(d, req("POST", URL, { ...again, client_id: "c2", expected_return: "2026-11-20T14:00:00Z" }));
  assertEquals([other.status, (await other.json()).error], [409, "hike_already_active"]);
});

Deno.test("v1-guardian cancel_start: закриває саме цей старт; Наглядача сповіщаємо, лише якщо похід був", async () => {
  const sent: Sent = [];
  const d = db({
    "rpc.cancel_hike_start": { data: HIKE, error: null },
    "hikes.select": { data: hike({ status: "closed" }), error: null },
    "hike_guardians.select": { data: [{ guardian_id: PETRO }], error: null },
  });
  const res = await run(d, req("POST", URL, { action: "cancel_start", client_id: "c1" }), OLENA, { sent });
  assertEquals([res.status, (await res.json()).data.hike], [200, null]);
  assertEquals(d.calls.find((c) => c.key === "rpc.cancel_hike_start")!.args[0], { p_owner: OLENA, p_client_id: "c1", p_now: NOW.toISOString() });
  assertEquals(sent.map((s) => s.token), ["tok-2222"]);

  const quiet: Sent = [];
  const none = await run(db({ "rpc.cancel_hike_start": { data: null, error: null } }), req("POST", URL, { action: "cancel_start", client_id: "c1" }), OLENA, { sent: quiet });
  assertEquals([none.status, quiet.length], [200, 0]);
  assertEquals((await run(db(), req("POST", URL, { action: "cancel_start" }))).status, 422);

  // Старт, що дійшов після скасування, походу не створює.
  const late = await run(
    db({ "guardian_links.select": { data: [{ guardian_id: PETRO, status: "accepted" }], error: null }, "rpc.hike_start": { data: null, error: { message: "start_cancelled" } } }),
    req("POST", URL, { action: "start", client_id: "c1", route: [{ lat: 50.4, lng: 28.6 }], expected_return: "2026-11-20T14:00:00Z", guardian_ids: [PETRO] }),
  );
  assertEquals([late.status, (await late.json()).error], [409, "start_cancelled"]);
});

Deno.test("v1-guardian track: людина стоїть на місці — місце свіже; хибне, неточне й старіше його не псують", async () => {
  const l = liveHike({ last_lat: 50.42, last_lng: 28.62, last_accuracy: 9, last_at: "2026-11-20T11:30:00+00:00" });
  // Та сама точка, але вимір новий, — місце підтверджено.
  await l.send(0, { seq: 7, points: [fix(50.42, "11:58")], newest_age_s: 120 });
  assertEquals(l.place(), [50.42, "2026-11-20T11:58:00.000Z"]);
  // Нових точок немає зовсім — лише «я тут»; у трек нічого не пишемо.
  const here = { lat: 50.4201, lng: 28.62, t: "2026-11-20T11:59:55Z", acc: 12, age_s: 5 };
  const view = await l.send(0, { seq: 8, here });
  assertEquals([...l.place(), l.points.length, view.track_seq], [50.4201, "2026-11-20T11:59:55.000Z", 1, 8]);
  for (const [i, h] of [
    { ...here, lat: 50.5, t: "2026-11-20T11:00:00Z", age_s: 3600 }, { ...here, lat: 50.5, t: "2026-11-20T12:01:00Z", acc: 400 }, { ...here, lat: 500 },
    { ...here, lat: 50.5, age_s: undefined }, { ...here, lat: 50.5, t: "щойно" }, "тут", null,
  ].entries()) {
    await l.send(1, { seq: 9 + i, here: h });
    assertEquals(l.place(), [50.4201, "2026-11-20T11:59:55.000Z"], JSON.stringify(h));
  }
});
