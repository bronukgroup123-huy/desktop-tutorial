// Лише вигадані значення.
import assert from "node:assert/strict";
import { test } from "node:test";
import { storeConfigError } from "./check-store-config.mjs";

const ref = "a".repeat(20);
const url = `https://${ref}.supabase.co`;
const part = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const jwt = (claims) => `${part({ alg: "HS256" })}.${part(claims)}.fixture`;

test("the store build accepts only the public key of its own project", () => {
  assert.equal(storeConfigError({ url, key: `sb_publishable_${"x".repeat(24)}` }), null);
  assert.equal(storeConfigError({ url, key: jwt({ role: "anon", ref }) }), null);
  for (const key of ["", undefined, "x", `sb_secret_${"x".repeat(24)}`, jwt({ role: "service_role", ref }), jwt({ role: "anon", ref: "b".repeat(20) }), jwt({ ref }), "eyJ.eyJ.x"]) {
    const error = storeConfigError({ url, key });
    assert.match(error, /public client key/);
    if (key && key.length > 1) assert.ok(!error.includes(key));
  }
  for (const bad of ["", undefined, `http://${ref}.supabase.co`, `https://${ref}.supabase.co.evil.test`, `${url}\nX=1`]) {
    assert.match(storeConfigError({ url: bad, key: `sb_publishable_${"x".repeat(24)}` }), /SUPABASE_URL/);
  }
});
