import assert from "node:assert/strict";
import test from "node:test";
import { checkMigrationHistory } from "./check-migration-history.mjs";

const A = "20260910000000", B = "20260911000000", C = "20260912000000";
const row = (local, remote) => ({ local, remote, time: "2026-09-10 00:00:00" });
const list = (...migrations) => JSON.stringify({ migrations, message: "" });

test("new migrations after the last applied one are allowed", () => {
  assert.deepEqual(checkMigrationHistory(list(row(A, A), row(B, B), row(C, ""))), {
    applied: 2, lastApplied: B, pending: [C],
  });
  assert.deepEqual(checkMigrationHistory(list(row(A, A))).pending, []);
});

test("an empty server history stops the deploy", () => {
  assert.throws(() => checkMigrationHistory(list(row(A, ""), row(B, ""))), /history is empty/);
});

test("a gap in the server history stops the deploy", () => {
  assert.throws(() => checkMigrationHistory(list(row(A, A), row(B, ""), row(C, C))), new RegExp(`older.*${B}`));
});

test("a migration that only the server knows stops the deploy", () => {
  assert.throws(() => checkMigrationHistory(list(row(A, A), row("", B))), new RegExp(`missing in the repository: ${B}`));
});

test("an unknown output format is never read as a healthy history", () => {
  for (const text of ["", "  LOCAL | REMOTE\n", "{}", "[]", list(), '{"migrations":{}}', '{"_tag":"Error","error":{}}']) {
    assert.throws(() => checkMigrationHistory(text), /refusing to touch the database/, text);
  }
  for (const bad of [{ local: A }, { local: null, remote: A }, row("`" + A + "`", A), row("", ""), row(A, B), null]) {
    assert.throws(() => checkMigrationHistory(list(row(A, A), bad)), /Unexpected migration list row/);
  }
});
