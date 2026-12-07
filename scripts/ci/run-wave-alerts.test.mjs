import assert from "node:assert/strict";
import test from "node:test";
import { runWaveAlerts } from "./run-wave-alerts.mjs";

const OIDC_TOKEN = "eyJhbGciOiJSUzI1NiJ9.eyJhdWQiOiJ0ZXN0In0.signature";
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
        : jsonResponse(200, { data: { users: 2, areas: 3, sent: 1, skipped: 1 } });
    },
    write: (line) => lines.push(line),
    appendSummary: (path, content) => summaries.push({ path, content }),
  });

  assert.deepEqual(result, { users: 2, areas: 3, sent: 1, skipped: 1 });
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
    content: '### Сповіщення про хвилі: {"users":2,"areas":3,"sent":1,"skipped":1}\n',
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

test("non-JSON Edge Function failures still identify the HTTP stage", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return calls === 1
          ? jsonResponse(200, { value: OIDC_TOKEN })
          : { ok: false, status: 502, json: () => Promise.reject(new SyntaxError("HTML response")) };
      },
      write: () => {},
    }),
    /v1-wave-alerts returned HTTP 502/,
  );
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
});
