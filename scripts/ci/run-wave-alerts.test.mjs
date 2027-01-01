import assert from "node:assert/strict";
import test from "node:test";
import { runWaveAlerts } from "./run-wave-alerts.mjs";

const OIDC_TOKEN = "header.payload.signature";
const env = {
  SUPABASE_PROJECT_ID: "abcdefghijklmnopqrst",
  ACTIONS_ID_TOKEN_REQUEST_URL: "https://pipelines.actions.githubusercontent.com/oidc?apiVersion=2.0",
  ACTIONS_ID_TOKEN_REQUEST_TOKEN: "oidc-request-token",
  GITHUB_STEP_SUMMARY: "/tmp/summary",
};

function jsonResponse(status, payload) {
  return {
    ok: status >= 200 && status < 300,
    status,
    json: () => Promise.resolve(payload),
  };
}

test("requests a scoped GitHub OIDC token and sends it only to handler auth", async () => {
  const requests = [];
  const lines = [];
  const summaries = [];
  const result = await runWaveAlerts({
    env,
    fetchImpl: async (url, init) => {
      requests.push({ url: String(url), init });
      return requests.length === 1
        ? jsonResponse(200, { value: OIDC_TOKEN })
        : jsonResponse(200, { data: { users: 2, areas: 3, sent: 1, skipped: 1, remaining: 0, failed: 0 } });
    },
    write: (line) => lines.push(line),
    appendSummary: (path, content) => summaries.push({ path, content }),
  });

  // попередня версія сервера ще не рахує непідтверджених
  assert.deepEqual(result, { users: 2, areas: 3, sent: 1, skipped: 1, remaining: 0, failed: 0, unconfirmed: 0 });
  const oidcUrl = new URL(requests[0].url);
  assert.equal(
    oidcUrl.searchParams.get("audience"),
    "https://abcdefghijklmnopqrst.supabase.co/functions/v1/v1-wave-alerts",
  );
  assert.equal(requests[0].init.headers.Authorization, "bearer oidc-request-token");
  assert.equal(requests[1].init.headers["x-mr-github-oidc"], OIDC_TOKEN);
  assert.equal(requests[1].init.headers.Authorization, undefined);
  assert.equal(requests[1].init.headers.apikey, undefined);
  assert(lines.includes(`::add-mask::${OIDC_TOKEN}`));
  assert(!lines.join("\n").includes("oidc-request-token"));
  assert.deepEqual(summaries, [{
    path: "/tmp/summary",
    content: '### Сповіщення про хвилі: {"users":2,"areas":3,"sent":1,"skipped":1,"remaining":0,"failed":0,"unconfirmed":0}\n',
  }]);
});

test("missing GitHub OIDC configuration fails before any request", async () => {
  await assert.rejects(
    () => runWaveAlerts({
      env: { SUPABASE_PROJECT_ID: env.SUPABASE_PROJECT_ID },
      fetchImpl: () => assert.fail("must not fetch"),
    }),
    /ACTIONS_ID_TOKEN_REQUEST_URL is required/,
  );
});

test("GitHub OIDC HTTP failures identify the failed stage", async () => {
  await assert.rejects(
    () => runWaveAlerts({ env, fetchImpl: async () => jsonResponse(403, { message: "denied" }) }),
    /GitHub OIDC returned HTTP 403/,
  );
});

test("GitHub OIDC request token is never sent to an untrusted endpoint", async () => {
  await assert.rejects(
    () => runWaveAlerts({
      env: { ...env, ACTIONS_ID_TOKEN_REQUEST_URL: "https://attacker.test/oidc" },
      fetchImpl: () => assert.fail("must not fetch"),
    }),
    /is not a trusted GitHub endpoint/,
  );
});

test("invalid OIDC token text cannot inject a GitHub workflow command", async () => {
  const lines = [];
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => jsonResponse(200, { value: "safe\n::warning::injected" }),
      write: (line) => lines.push(line),
    }),
    /GitHub OIDC returned an invalid token/,
  );
  assert.deepEqual(lines, []);
});

test("Edge Function failures expose only HTTP status and a safe error code", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return calls === 1
          ? jsonResponse(200, { value: OIDC_TOKEN })
          : jsonResponse(401, { error: "unauthorized", message: `secret ${OIDC_TOKEN}` });
      },
      write: () => {},
    }),
    (error) => {
      assert.equal(error.message, "v1-wave-alerts returned HTTP 401 (unauthorized)");
      assert(!error.message.includes(OIDC_TOKEN));
      return true;
    },
  );
});

/** Кожен виклик функції — наступна відповідь; токен GitHub видається щоразу. */
function server(answers) {
  const state = { tokens: 0, calls: 0, pauses: 0, lines: [], clock: 0 };
  return {
    state,
    options: {
      env,
      fetchImpl: async (url) => {
        if (!String(url).includes("/functions/v1/")) {
          state.tokens += 1;
          return jsonResponse(200, { value: OIDC_TOKEN });
        }
        const answer = answers[Math.min(state.calls, answers.length - 1)];
        state.calls += 1;
        if (answer instanceof Error) throw answer;
        return answer;
      },
      write: (line) => state.lines.push(line),
      appendSummary: () => {},
      now: () => state.clock,
      pause: async (ms) => {
        state.pauses += 1;
        state.clock += ms;
      },
    },
  };
}
const batch = (o) => jsonResponse(200, { data: { users: 5, areas: 6, sent: 1, skipped: 0, remaining: 0, failed: 0, ...o } });
const broken = { ok: false, status: 502, json: () => Promise.reject(new SyntaxError("HTML response")) };

test("calls the function until nobody is left, with a fresh token each time", async () => {
  const s = server([batch({ remaining: 6 }), batch({ remaining: 1 }), batch({ users: 0, areas: 0, sent: 0, remaining: 1 }), batch({ users: 1, areas: 1 })]);
  assert.deepEqual(await runWaveAlerts(s.options), { users: 11, areas: 13, sent: 3, skipped: 0, remaining: 0, failed: 0, unconfirmed: 0 });
  assert.deepEqual([s.state.calls, s.state.tokens, s.state.pauses], [4, 4, 1]);
});

test("one server failure does not cancel the rest; three in a row fail the job", async () => {
  const once = server([batch({ remaining: 6 }), broken, new TypeError("network"), batch({})]);
  assert.equal((await runWaveAlerts(once.options)).users, 10);
  const down = server([broken]);
  await assert.rejects(() => runWaveAlerts(down.options), /v1-wave-alerts returned HTTP 502/);
  assert.equal(down.state.calls, 3);
});

test("running out of time fails the job; users that kept failing are a warning", async () => {
  const slow = server([batch({ users: 0, areas: 0, sent: 0, remaining: 3 })]);
  await assert.rejects(() => runWaveAlerts(slow.options), /3 users left/);
  const some = server([batch({ failed: 2, unconfirmed: 4 })]);
  assert.equal((await runWaveAlerts(some.options)).unconfirmed, 4);
  assert(some.state.lines.some((l) => l.startsWith("::warning::") && l.includes("4 alerts is unconfirmed")));
  assert(some.state.lines.some((l) => l.startsWith("::warning::") && l.includes("2 users")));
});

test("warns when the morning database schedule left people unchecked", async () => {
  const warned = async (at, answer) => {
    const s = server([answer]);
    s.state.clock = Date.parse(at);
    await runWaveAlerts(s.options);
    return s.state.lines.some((l) => l.startsWith("::warning::") && l.includes("morning database schedule"));
  };
  assert.equal(await warned("2027-01-15T08:00:00Z", batch({})), true); // 10:00 взимку
  assert.equal(await warned("2027-07-15T07:00:00Z", batch({})), true); // 10:00 влітку
  assert.equal(await warned("2027-01-15T07:59:00Z", batch({})), false);
  assert.equal(await warned("2027-01-15T13:00:00Z", batch({ users: 0, areas: 0, sent: 0 })), false);
});

test("invalid success payloads fail closed", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return calls === 1
          ? jsonResponse(200, { value: OIDC_TOKEN })
          : jsonResponse(200, { data: { users: "two", areas: 3, sent: 1, skipped: 1 } });
      },
      write: () => {},
    }),
    /invalid data.users/,
  );
  await assert.rejects(() => runWaveAlerts(server([batch({ unconfirmed: -1 })]).options), /invalid data.unconfirmed/);
});
