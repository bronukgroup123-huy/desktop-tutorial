import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

const workflow = readFileSync(new URL("../../.github/workflows/smoke-test.yml", import.meta.url), "utf8");

function runFixture(step, response, status = 0) {
  const body = workflow.split(`      - name: ${step}\n`)[1]
    .split(/^ {0,6}\S/m)[0].split("        run: |\n")[1];
  assert.ok(body);
  const dir = mkdtempSync(join(tmpdir(), "smoke-credentials-"));
  try {
    const output = join(dir, "output");
    writeFileSync(output, "");
    // All requests stay local. This substitutes canned provider responses for curl.
    const script = 'curl() { printf "%s" "$FIXTURE"; return "$FIXTURE_STATUS"; }\n' + body;
    const result = spawnSync("bash", ["-e", "-o", "pipefail", "-c", script], {
      encoding: "utf8",
      env: {
        PATH: process.env.PATH,
        GITHUB_OUTPUT: output,
        FIXTURE: JSON.stringify(response),
        FIXTURE_STATUS: String(status),
        PROJECT_ID: "fixture",
        SUPABASE_ACCESS_TOKEN: "fixture",
        ANON_KEY: "sb_publishable_fixture",
        TEST_EMAIL: "fixture@example.invalid",
        TEST_PASSWORD: 'fixture"password',
      },
    });
    assert.ifError(result.error);
    return { ...result, output: readFileSync(output, "utf8") };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const keys = "Fetch API keys from Management API";
const login = "Sign in and get JWT";

test("smoke masks valid provider-format project keys before writing step outputs", () => {
  for (const response of [
    [
      { type: "publishable", api_key: "sb_publishable_fixture" },
      { type: "secret", api_key: "sb_secret_fixture" },
    ],
    [
      { name: "anon", api_key: "abc.anon.sig" },
      { name: "service_role", api_key: "abc.service.sig" },
    ],
  ]) {
    const r = runFixture(keys, response);
    assert.equal(r.status, 0, r.stderr);
    assert.equal(r.stdout.trim().split("\n").length, 2);
    assert.ok(r.stdout.startsWith("::add-mask::"));
    assert.match(r.output, /^anon_key=.*\nservice_key=.*\n$/);
  }
});

test("smoke rejects malformed provider keys without emitting any credential", () => {
  const r = runFixture(keys, [
    { type: "publishable", api_key: "sb_publishable_fixture" },
    { type: "secret", api_key: "invalid fixture credential" },
  ]);
  assert.notEqual(r.status, 0);
  assert.equal(r.output, "");
  assert.doesNotMatch(r.stdout + r.stderr, /::add-mask::|invalid fixture credential/);
});

test("smoke accepts a well-shaped user token and masks it", () => {
  const r = runFixture(login, { access_token: "abc.user.sig" });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.stdout, "::add-mask::abc.user.sig\n");
  assert.equal(r.output, "jwt=abc.user.sig\n");
});

test("smoke leaves output empty after a failed or malformed auth response", () => {
  for (const [fixture, status] of [
    [{ access_token: "abc.user.sig" }, 22],
    [{ access_token: "invalid fixture token" }, 0],
    [{ access_token: 123 }, 0],
  ]) {
    const r = runFixture(login, fixture, status);
    assert.notEqual(r.status, 0);
    assert.equal(r.output, "");
    assert.doesNotMatch(r.stdout + r.stderr, /::add-mask::|invalid fixture token/);
  }
});
