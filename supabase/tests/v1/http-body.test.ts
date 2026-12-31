import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.19";
import { handle, HttpError, readJson } from "../../functions/_shared/http.ts";

Deno.test("http: bounded JSON accepts a normal maximum-size contour fixture", async () => {
  const body = { forest_contour: [Array.from({ length: 4000 }, (_, i) => [24.1234567890123 + i / 1e7, 49.1234567890123])] };
  assertEquals(await readJson(new Request("http://x", { method: "POST", body: JSON.stringify(body) })), body);
});

Deno.test("http: oversized JSON returns 413 before handler mutation", async () => {
  const payload = JSON.stringify({ text: "а".repeat(300_000) });
  let mutated = false;
  const h = handle(async (req) => {
    await readJson(req);
    mutated = true;
    return new Response();
  });
  const res = await h(new Request("http://x", { method: "POST", body: payload }));
  assertEquals(res.status, 413);
  assertEquals(mutated, false);
  assertEquals((await res.json()).error, "payload_too_large");
});

Deno.test("http: declared oversized JSON returns 413 without consuming body", async () => {
  const req = new Request("http://x", {
    method: "POST", body: '{}', headers: { "Content-Length": "524289" },
  });
  const err = await assertRejects(() => readJson(req), HttpError);
  assertEquals([err.status, err.code], [413, "payload_too_large"]);
});

Deno.test("http: stream byte limit cannot be relaxed by a shorter Content-Length", async () => {
  let sent = 0;
  let cancelled = false;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      sent++;
      controller.enqueue(new Uint8Array(64 * 1024).fill(32));
      if (sent === 20) controller.close();
    },
    cancel() { cancelled = true; },
  });
  const req = new Request("http://x", {
    method: "POST", body: stream, headers: { "Content-Length": "10" },
  });
  const err = await assertRejects(() => readJson(req), HttpError);
  assertEquals([err.status, err.code], [413, "payload_too_large"]);
  assertEquals(sent < 20, true);
  assertEquals(cancelled, true);
});

Deno.test("http: malformed and empty JSON retain 400", async () => {
  for (const body of ["", "{"]) {
    const err = await assertRejects(() => readJson(new Request("http://x", { method: "POST", body })), HttpError);
    assertEquals([err.status, err.code], [400, "invalid_json"]);
  }
});

Deno.test("http: accepted byte boundary and split UTF-8 retain JSON semantics", async () => {
  const body = JSON.stringify("x".repeat(512 * 1024 - 2));
  assertEquals(await readJson(new Request("http://x", { method: "POST", body })), JSON.parse(body));
  const data = new TextEncoder().encode('{"text":"ї"}');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const byte of data) controller.enqueue(Uint8Array.of(byte));
      controller.close();
    },
  });
  assertEquals(await readJson(new Request("http://x", { method: "POST", body: stream })), { text: "ї" });
});

Deno.test("http: stream read failure is 400, not successful or an internal error", async () => {
  const req = new Request("http://x", {
    method: "POST",
    body: new ReadableStream<Uint8Array>({ pull(controller) { controller.error(new Error("read failed")); } }),
  });
  const err = await assertRejects(() => readJson(req), HttpError);
  assertEquals([err.status, err.code], [400, "invalid_json"]);
});
