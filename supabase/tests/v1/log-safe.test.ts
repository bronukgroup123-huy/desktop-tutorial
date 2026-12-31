import { assertEquals } from "jsr:@std/assert@1.0.19";
import { logProviderFailure } from "../../functions/_shared/log-safe.ts";

Deno.test("provider log: fixed operation plus only allow-listed diagnostic metadata", () => {
  const calls: unknown[][] = [];
  const old = console.warn;
  console.warn = (...args) => { calls.push(args); };
  try {
    const privateFields = {
      message: "synthetic-private-message",
      details: { authorization: "synthetic-private-header" },
      hint: "synthetic-private-hint",
      stack: "synthetic-private-stack",
    };
    logProviderFailure("warn", "fixed event", { ...privateFields, status: 503, code: "23505" });
    logProviderFailure("warn", "fixed event", { ...privateFields, statusCode: 429, code: "untrusted-code" });
    logProviderFailure("warn", "fixed event", { ...privateFields, status: Infinity, code: null });
    logProviderFailure("warn", "fixed event", new Error(privateFields.message));
    logProviderFailure("warn", "fixed event", privateFields.message);
    logProviderFailure("warn", "fixed event", { get status() { throw new Error("getter must not run"); } });
  } finally {
    console.warn = old;
  }
  assertEquals(calls, [
    ["fixed event", { status: 503, code: "23505" }],
    ["fixed event", { status: 429 }],
    ["fixed event", {}],
    ["fixed event", { type: "Error" }],
    ["fixed event", {}],
    ["fixed event", {}],
  ]);
});

function diagnostics(error: unknown, includeLocation = false): unknown {
  const calls: unknown[][] = [];
  const original = console.error;
  console.error = (...args) => calls.push(args);
  try {
    logProviderFailure("error", "fixed event", error, includeLocation);
  } finally {
    console.error = original;
  }
  assertEquals(calls.length, 1);
  return calls[0][1];
}

Deno.test("provider log: recognized SQLSTATE and PostgREST code formats", () => {
  for (const code of ["42703", "22P02", "P0001", "53300", "PGRST301", "ZX123", "PGRST9", "PGRST12345"]) {
    assertEquals(diagnostics({ code, message: "synthetic message" }), { code });
  }
  for (const code of ["42703\n", "PGRST301\n", "1234", "PGRST", "PGRST-301", "p0001", "PGRSTfoo", "PGRST" + "1".repeat(1000)]) {
    assertEquals(diagnostics({ code }), {});
  }
});

Deno.test("provider log: only fixed builtin error type names; no provider-supplied name or getter", () => {
  for (const [error, type] of [
    [new Error("synthetic"), "Error"],
    [new TypeError("synthetic"), "TypeError"],
    [new RangeError("synthetic"), "RangeError"],
    [new ReferenceError("synthetic"), "ReferenceError"],
    [new SyntaxError("synthetic"), "SyntaxError"],
    [new EvalError("synthetic"), "EvalError"],
    [new URIError("synthetic"), "URIError"],
    [new AggregateError([], "synthetic"), "AggregateError"],
    [new DOMException("synthetic", "AbortError"), "DOMException"],
  ] as const) {
    Object.defineProperty(error, "name", { get() { throw new Error("must not read error.name"); } });
    assertEquals(diagnostics(error), { type });
  }
  assertEquals(diagnostics({ name: "TypeError", type: "synthetic-secret" }), {});
  class CustomError extends Error {}
  assertEquals(diagnostics(new CustomError("synthetic")), {});
  assertEquals(diagnostics(new Proxy({}, { getPrototypeOf() { throw new Error("synthetic"); } })), {});
});

Deno.test("provider log: source location is opt-in, restricted to our code and excludes complete URLs and source text", () => {
  const source = new URL("../../functions/_shared/v1/guardian.ts", import.meta.url).href;
  const secret = "synthetic-secret";
  const e = new TypeError(secret);
  Object.defineProperty(e, "stack", {
    value: [
      "TypeError: " + secret,
      "    at outside (https://example.test/" + secret + ".ts:8:12)",
      "    at outside (file:///tmp/" + secret + "/_shared/v1/guardian.ts:9:12)",
      "    at outside (" + source + "?token=" + secret + ":10:12)",
      "    at outside (" + source.replace("guardian.ts", secret + ".ts") + ":11:12)",
      "    at " + source + ":42:12",
    ].join("\n"),
  });
  assertEquals(diagnostics(e), { type: "TypeError" });
  assertEquals(diagnostics(e, true), { type: "TypeError", file: "_shared/v1/guardian.ts", line: 42 });
  assertEquals(diagnostics({ stack: e.stack }, true), {});
  let invoked = 0;
  const accessor = new RangeError(secret);
  Object.defineProperty(accessor, "stack", { get() { invoked++; return secret; } });
  assertEquals(diagnostics(accessor, true), { type: "RangeError" });
  const nameAccessor = new TypeError(secret);
  Object.defineProperty(nameAccessor, "name", { get() { invoked++; return secret; } });
  assertEquals(diagnostics(nameAccessor, true), { type: "TypeError" });
  const messageAccessor = new TypeError(secret);
  Object.defineProperty(messageAccessor, "message", { value: { toString() { invoked++; return secret; } } });
  assertEquals(diagnostics(messageAccessor, true), { type: "TypeError" });
  assertEquals(invoked, 0);
});

Deno.test("provider log: each tracked handler source path is eligible for a safe location", async () => {
  const root = new URL("../../functions/", import.meta.url);
  async function inspect(dir: URL, prefix = "") {
    for await (const entry of Deno.readDir(dir)) {
      if (entry.isDirectory) {
        // Only our Edge Function and shared-module source directories.
        if (prefix || entry.name === "_shared" || entry.name === "regions" || entry.name.startsWith("v1-")) {
          await inspect(new URL(entry.name + "/", dir), prefix + entry.name + "/");
        }
      } else if (entry.isFile && entry.name.endsWith(".ts") && !entry.name.endsWith("_test.ts") && !entry.name.endsWith(".test.ts")) {
        const path = prefix + entry.name;
        const error = new Error("synthetic");
        Object.defineProperty(error, "stack", { value: "Error: synthetic\n    at " + new URL(path, root).href + ":1:1" });
        assertEquals(diagnostics(error, true), { type: "Error", file: path, line: 1 }, path);
      }
    }
  }
  await inspect(root);
});

Deno.test("provider log: native multiline message cannot be mistaken for the failure frame", () => {
  const root = new URL("../../functions/", import.meta.url);
  const error = new TypeError("synthetic\n    at " + new URL("_shared/v1/guardian.ts", root).href + ":123:4");
  // The real frames here are in the test runner, not our deployed source.
  assertEquals(diagnostics(error, true), { type: "TypeError" });
});
