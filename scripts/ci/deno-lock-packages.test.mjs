import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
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

test("Firebase transitive forge is resolved to a patched version and scanned", () => {
  const lock = JSON.parse(readFileSync(new URL("../../deno.lock", import.meta.url), "utf8"));
  const forge = osvDocument([lock]).results[0].packages
    .map((p) => p.package).filter((p) => p.name === "node-forge");
  assert.ok(forge.length > 0, "node-forge must be included in OSV input while Firebase Admin depends on it");
  for (const p of forge) {
    assert.match(p.version, /^\d+\.\d+\.\d+$/);
    const [major, minor] = p.version.split(".").map(Number);
    assert.ok(major > 1 || (major === 1 && minor >= 6), "resolved node-forge must not regress below 1.6.0");
  }
});
