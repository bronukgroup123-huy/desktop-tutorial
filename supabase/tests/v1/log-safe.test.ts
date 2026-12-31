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
    ["fixed event", {}],
    ["fixed event", {}],
    ["fixed event", {}],
  ]);
});
