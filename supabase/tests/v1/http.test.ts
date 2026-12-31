import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1.0.19";
import {
  assertRegistered,
  bearerToken,
  handle,
  HttpError,
  requireHomeRegion,
  requireUser,
  serverServiceKeys,
} from "../../functions/_shared/http.ts";
import { verifyAs, verifyNone } from "./mock-db.ts";

Deno.test("http: HttpError → { error, message } з тим самим статусом", async () => {
  const h = handle(() => Promise.reject(new HttpError(403, "outside_home_region", "Поза областю")));
  const res = await h(new Request("http://x/v1", { method: "GET" }));
  assertEquals(res.status, 403);
  assertEquals(await res.json(), { error: "outside_home_region", message: "Поза областю" });
});

Deno.test("http: HttpError без повідомлення → тільки { error }", async () => {
  const h = handle(() => Promise.reject(new HttpError(400, "invalid_bbox")));
  const res = await h(new Request("http://x/v1"));
  assertEquals(await res.json(), { error: "invalid_bbox" });
});

Deno.test("http: непередбачена помилка → 500 internal_error без деталей", async () => {
  const h = handle(() => Promise.reject(new Error("secret stack")));
  const res = await h(new Request("http://x/v1"));
  assertEquals(res.status, 500);
  const body = await res.json();
  assertEquals(body.error, "internal_error");
  assertEquals(JSON.stringify(body).includes("secret"), false);
});

Deno.test("http: OPTIONS → 204 до виклику обробника", async () => {
  let called = false;
  const h = handle(() => { called = true; return Promise.resolve(new Response()); });
  const res = await h(new Request("http://x/v1", { method: "OPTIONS" }));
  assertEquals(res.status, 204);
  assertEquals(called, false);
});

Deno.test("http: 429 передає Retry-After", async () => {
  const h = handle(() => Promise.reject(new HttpError(429, "rate_limited", "Зачекайте", { "Retry-After": "60" })));
  const res = await h(new Request("http://x/v1"));
  assertEquals(res.status, 429);
  assertEquals(res.headers.get("Retry-After"), "60");
});

Deno.test("http: bearerToken", () => {
  assertEquals(bearerToken(new Request("http://x", { headers: { Authorization: "Bearer abc" } })), "abc");
  assertEquals(bearerToken(new Request("http://x", { headers: { Authorization: "Basic abc" } })), null);
  assertEquals(bearerToken(new Request("http://x")), null);
});

Deno.test("http: server keys — default secret first, legacy fallback retained", () => {
  const values: Record<string, string> = {
    SUPABASE_SECRET_KEYS: JSON.stringify({ default: "sb_secret_default", wave: "sb_secret_wave" }),
    SUPABASE_SERVICE_ROLE_KEY: "legacy-service-role",
  };
  assertEquals(serverServiceKeys((name) => values[name]), ["sb_secret_default", "legacy-service-role"]);
  assertEquals(serverServiceKeys((name) => name === "SUPABASE_SERVICE_ROLE_KEY" ? "legacy-only" : undefined), ["legacy-only"]);
});

Deno.test("http: malformed or missing server key configuration fails closed", () => {
  for (const values of [
    { SUPABASE_SECRET_KEYS: "not-json" },
    {},
  ]) {
    const err = assertThrows(
      () => serverServiceKeys((name) => (values as Record<string, string>)[name]),
      HttpError,
    );
    assertEquals([err.status, err.code], [500, "internal_error"]);
  }
});

Deno.test("http: requireUser без токена → 401", async () => {
  const err = await assertRejects(() => requireUser(new Request("http://x"), verifyAs("u1")), HttpError);
  assertEquals(err.status, 401);
});

Deno.test("http: requireUser з недійсним токеном → 401", async () => {
  const r = new Request("http://x", { headers: { Authorization: "Bearer bad" } });
  const err = await assertRejects(() => requireUser(r, verifyNone), HttpError);
  assertEquals(err.code, "unauthorized");
});

Deno.test("http: гість → 403 registration_required (ADR-001)", () => {
  const err = assertThrows(() => assertRegistered({ id: "g", isAnonymous: true }), HttpError);
  assertEquals(err.status, 403);
  assertEquals(err.code, "registration_required");
  assertRegistered({ id: "u", isAnonymous: false }); // не кидає
});

Deno.test("http: без Home Region → 409 home_region_required", () => {
  const err = assertThrows(() => requireHomeRegion(null), HttpError);
  assertEquals(err.status, 409);
  assertEquals(requireHomeRegion(7), 7);
});

Deno.test("http: unexpected provider diagnostic remains private", async () => {
  const calls: unknown[][] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => calls.push(args);
  const marker = "synthetic-private-provider-detail";
  try {
    const h = handle(() => Promise.reject(new Error(marker)));
    assertEquals((await h(new Request("http://x/v1"))).status, 500);
  } finally {
    console.error = original;
  }
  assertEquals(calls.length, 1);
  assertEquals(Deno.inspect(calls).includes(marker), false);
});

Deno.test("http: unhandled error logs only native type, code and our file/line", async () => {
  const calls: unknown[][] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => calls.push(args);
  const e = Object.assign(new TypeError("synthetic-private-url https://example.test/token"), { code: "42703" });
  Object.defineProperty(e, "stack", { value: "TypeError: synthetic\n    at " + new URL("../../functions/_shared/http.ts", import.meta.url).href + ":123:4" });
  try {
    const res = await handle(() => Promise.reject(e))(new Request("http://x/v1"));
    assertEquals(res.status, 500);
    assertEquals((await res.json()).error, "internal_error");
  } finally {
    console.error = original;
  }
  assertEquals(calls, [["[v1] unhandled error:", { type: "TypeError", code: "42703", file: "_shared/http.ts", line: 123 }]]);
});

Deno.test("http: actual native stack reports our handler source, not message or test path", async () => {
  const calls: unknown[][] = [];
  const original = console.error;
  console.error = (...args) => calls.push(args);
  const marker = "synthetic-private 50.12345 https://example.test/token";
  try {
    const res = await handle(() => { throw new TypeError(marker); })(new Request("http://x/v1"));
    assertEquals(res.status, 500);
  } finally {
    console.error = original;
  }
  assertEquals(calls.length, 1);
  const info = calls[0][1] as { type: string; file: string; line: number };
  assertEquals(info.type, "TypeError");
  assertEquals(info.file, "_shared/http.ts");
  assertEquals(Number.isSafeInteger(info.line) && info.line > 0, true);
  assertEquals(JSON.stringify(calls).includes(marker), false);
  assertEquals(JSON.stringify(calls).includes("file:///"), false);
});
