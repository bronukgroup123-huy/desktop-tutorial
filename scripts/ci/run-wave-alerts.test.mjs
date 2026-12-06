import assert from "node:assert/strict";
import test from "node:test";
import { runWaveAlerts } from "./run-wave-alerts.mjs";

const env = {
  SUPABASE_ACCESS_TOKEN: "management-token",
  SUPABASE_PROJECT_ID: "abcdefghijklmnopqrst",
  GITHUB_STEP_SUMMARY: "/tmp/summary",
};

function jsonResponse(status, payload) {
  return {
    ok: status >= 200 && status < 300,
    status,
    json: () => Promise.resolve(payload),
  };
}

test("prefers the default secret key and sends it only to handler auth", async () => {
  const requests = [];
  const lines = [];
  const summaries = [];
  const result = await runWaveAlerts({
    env,
    fetchImpl: async (url, init) => {
      requests.push({ url, init });
      return requests.length === 1
        ? jsonResponse(200, [
          { name: "service_role", type: "legacy", api_key: "legacy-service-key" },
          { name: "default", type: "secret", api_key: "sb_secret_wave_alerts" },
        ])
        : jsonResponse(200, { data: { users: 2, areas: 3, sent: 1, skipped: 1 } });
    },
    write: (line) => lines.push(line),
    appendSummary: (path, content) => summaries.push({ path, content }),
  });

  assert.deepEqual(result, { users: 2, areas: 3, sent: 1, skipped: 1 });
  assert.equal(requests[1].init.headers.Authorization, undefined);
  assert.equal(requests[1].init.headers.apikey, undefined);
  assert.equal(requests[1].init.headers["x-mr-server-key"], "sb_secret_wave_alerts");
  assert(lines.includes("::add-mask::sb_secret_wave_alerts"));
  assert(lines.includes("::add-mask::legacy-service-key"));
  assert(!lines.join("\n").includes("management-token"));
  assert.deepEqual(summaries, [{
    path: "/tmp/summary",
    content: '### Сповіщення про хвилі: {"users":2,"areas":3,"sent":1,"skipped":1}\n',
  }]);
});

test("falls back to the legacy service_role key when no default secret exists", async () => {
  const requests = [];
  await runWaveAlerts({
    env,
    fetchImpl: async (url, init) => {
      requests.push({ url, init });
      return requests.length === 1
        ? jsonResponse(200, [{ name: "service_role", type: "legacy", api_key: "legacy-service-key" }])
        : jsonResponse(200, { data: { users: 0, areas: 0, sent: 0, skipped: 0 } });
    },
    write: () => {},
    appendSummary: () => {},
  });

  assert.equal(requests[1].init.headers.Authorization, undefined);
  assert.equal(requests[1].init.headers.apikey, undefined);
  assert.equal(requests[1].init.headers["x-mr-server-key"], "legacy-service-key");
});

test("retries with the legacy service_role key when the handler rejects the default secret", async () => {
  const requests = [];
  const result = await runWaveAlerts({
    env,
    fetchImpl: async (url, init) => {
      requests.push({ url, init });
      if (requests.length === 1) {
        return jsonResponse(200, [
          { name: "service_role", type: "legacy", api_key: "legacy-service-key" },
          { name: "default", type: "secret", api_key: "sb_secret_wave_alerts" },
        ]);
      }
      if (requests.length === 2) return jsonResponse(401, { error: "unauthorized" });
      return jsonResponse(200, { data: { users: 1, areas: 2, sent: 1, skipped: 0 } });
    },
    write: () => {},
    appendSummary: () => {},
  });

  assert.deepEqual(result, { users: 1, areas: 2, sent: 1, skipped: 0 });
  assert.equal(requests.length, 3);
  assert.equal(requests[1].init.headers["x-mr-server-key"], "sb_secret_wave_alerts");
  assert.equal(requests[2].init.headers["x-mr-server-key"], "legacy-service-key");
  assert.equal(requests[2].init.headers.Authorization, undefined);
  assert.equal(requests[2].init.headers.apikey, undefined);
});

test("missing configuration fails instead of silently skipping the schedule", async () => {
  await assert.rejects(() => runWaveAlerts({ env: {}, fetchImpl: () => assert.fail("must not fetch") }), /SUPABASE_ACCESS_TOKEN is required/);
});

test("Management API HTTP failures identify the failed stage", async () => {
  await assert.rejects(
    () => runWaveAlerts({ env, fetchImpl: async () => jsonResponse(401, { message: "token management-token rejected" }) }),
    /Supabase Management API returned HTTP 401/,
  );
});

test("missing server key fails before invoking the Edge Function", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return jsonResponse(200, [{ name: "anon", api_key: "public" }]);
      },
    }),
    /did not return one default secret or service_role key/,
  );
  assert.equal(calls, 1);
});

test("unsafe server key text cannot inject a GitHub workflow command", async () => {
  const lines = [];
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => jsonResponse(200, [{ name: "service_role", api_key: "safe\n::warning::injected" }]),
      write: (line) => lines.push(line),
    }),
    /did not return one default secret or service_role key/,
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
          ? jsonResponse(200, [{ name: "service_role", api_key: "service-secret" }])
          : jsonResponse(401, { error: "invalid_api_key", message: "secret service-secret" });
      },
      write: () => {},
    }),
    (error) => {
      assert.equal(error.message, "v1-wave-alerts returned HTTP 401 (invalid_api_key)");
      assert(!error.message.includes("service-secret"));
      return true;
    },
  );
});

test("does not retry with legacy credentials for non-handler authorization errors", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return calls === 1
          ? jsonResponse(200, [
            { name: "service_role", type: "legacy", api_key: "legacy-service-key" },
            { name: "default", type: "secret", api_key: "sb_secret_wave_alerts" },
          ])
          : jsonResponse(401, { error: "invalid_api_key" });
      },
      write: () => {},
    }),
    /v1-wave-alerts returned HTTP 401 \(invalid_api_key\)/,
  );
  assert.equal(calls, 2);
});

test("non-JSON Edge Function failures still identify the HTTP stage", async () => {
  let calls = 0;
  await assert.rejects(
    () => runWaveAlerts({
      env,
      fetchImpl: async () => {
        calls += 1;
        return calls === 1
          ? jsonResponse(200, [{ name: "service_role", api_key: "service-secret" }])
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
          ? jsonResponse(200, [{ name: "service_role", api_key: "service-secret" }])
          : jsonResponse(200, { data: { users: "two", areas: 3, sent: 1, skipped: 1 } });
      },
      write: () => {},
    }),
    /invalid data.users/,
  );
});
