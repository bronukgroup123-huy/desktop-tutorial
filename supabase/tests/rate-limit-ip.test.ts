import { getClientIp } from "../functions/_shared/rate-limit.ts";

function assertIp(header: string | null, expected: string) {
  const req = new Request("https://example.test", {
    headers: header === null ? {} : { "x-forwarded-for": header },
  });
  const actual = getClientIp(req);
  if (actual !== expected) throw new Error(`Expected ${expected}, received ${actual}`);
}

Deno.test("IP limiter: preserves valid IPv4 and normalizes equivalent IPv6", () => {
  assertIp("192.0.2.1", "192.0.2.1");
  assertIp(" 192.0.2.1, 198.51.100.2", "192.0.2.1");
  assertIp("2001:0DB8:0000:0000:0000:0000:0000:0001", "2001:db8::1");
  assertIp("2001:db8::1", "2001:db8::1");
  assertIp("::ffff:192.0.2.1", "192.0.2.1");
  assertIp("::ffff:c000:201", "192.0.2.1");
});

Deno.test("IP limiter: missing or malformed addresses use the existing unknown bucket", () => {
  for (const header of [null, "", "unknown", "192.0.2.999", "192.000.2.1",
    "192.0.2.1:443", "[2001:db8::1]", "2001:db8::1%zone",
    "2001:::1", ", 198.51.100.2", "a".repeat(256)]) {
    assertIp(header, "unknown");
  }
});
