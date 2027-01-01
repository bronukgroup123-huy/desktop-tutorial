import assert from "node:assert/strict";
import test from "node:test";
import { checkDeployedFunctions } from "./check-deployed-functions.mjs";

const matrix = { open: "public", hook: "webhook_secret", user: "user_jwt", service: "service_role" };
const live = (changes = {}) => {
  const state = { open: false, hook: false, user: true, service: true, ...changes };
  return Object.entries(state).filter(([, value]) => value !== null)
    .map(([slug, verify_jwt]) => ({ slug, verify_jwt, status: "ACTIVE" }));
};
const list = (functions) => JSON.stringify({ functions, message: "" });

test("functions with the expected login protection pass", () => {
  assert.deepEqual(checkDeployedFunctions(list(live()), matrix), { checked: 4, extra: [] });
});

test("a protected function left open and an open one left closed are both reported", () => {
  assert.throws(() => checkDeployedFunctions(list(live({ user: false })), matrix), /user has verify_jwt=false/);
  assert.throws(() => checkDeployedFunctions(list(live({ hook: true })), matrix), /hook has verify_jwt=true/);
  const unknown = live().map(({ verify_jwt: _, ...rest }) => rest);
  assert.throws(() => checkDeployedFunctions(list(unknown), matrix), /verify_jwt=undefined/);
});

test("missing and inactive functions are reported, unknown ones are only listed", () => {
  assert.throws(() => checkDeployedFunctions(list(live({ service: null })), matrix), /service is not deployed/);
  const removed = live().map((item) => item.slug === "user" ? { ...item, status: "REMOVED" } : item);
  assert.throws(() => checkDeployedFunctions(list(removed), matrix), /user is REMOVED/);
  assert.deepEqual(checkDeployedFunctions(list(live({ old: false })), matrix).extra, ["old"]);
});

test("an unknown answer is a failure", () => {
  for (const text of ["", "{}", "[]", '{"functions":{}}']) {
    assert.throws(() => checkDeployedFunctions(text, matrix), /Function list/);
  }
});
