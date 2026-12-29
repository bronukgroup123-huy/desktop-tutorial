import assert from "node:assert/strict";
import test from "node:test";
import { npmPackage, osvDocument } from "./deno-lock-packages.mjs";

test("deno.lock npm keys become OSV packages, peers are dropped, duplicates merged", () => {
  assert.deepEqual(npmPackage("@scope/a@1.2.3_zod@3.25.76"), { name: "@scope/a", version: "1.2.3", ecosystem: "npm" });
  const doc = osvDocument([{ npm: { "zod@3.25.76": {}, "b@2.0.0-beta.1": {} } }, { npm: { "zod@3.25.76": {} } }]);
  assert.deepEqual(doc.results[0].packages.map((p) => `${p.package.name}@${p.package.version}`), ["zod@3.25.76", "b@2.0.0-beta.1"]);
});

test("an empty or unreadable list is an error, not a green scan", () => {
  assert.throws(() => osvDocument([{}]), /no npm packages/);
  assert.throws(() => npmPackage("zod"), /unexpected npm key/);
});
