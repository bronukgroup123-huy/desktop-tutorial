import {
  checkAndIncrementIpRateLimit,
  IP_RATE_LIMITS,
  RateLimitUnavailableError,
  rateLimitUnavailableResponse,
} from "../functions/_shared/rate-limit.ts";
import { enforceRateLimit, HttpError, requireLimitedUser, SHARED_IP_FACTOR, V1_RATE_LIMITS } from "../functions/_shared/http.ts";

function assertEquals(actual: unknown, expected: unknown): void {
  if (!Object.is(actual, expected)) {
    throw new Error(`Expected ${String(expected)}, received ${String(actual)}`);
  }
}

async function assertRejects(
  action: () => Promise<unknown>,
  errorClass: new (...args: never[]) => Error,
): Promise<Error> {
  let caught: unknown;
  try {
    await action();
  } catch (error) {
    caught = error;
  }
  if (!(caught instanceof errorClass)) {
    throw new Error(`Expected ${errorClass.name}, received ${String(caught)}`);
  }
  return caught;
}

function rateLimitDb(result: unknown) {
  let fromCalled = false;
  return {
    get fromCalled() {
      return fromCalled;
    },
    rpc: () => Promise.resolve(result),
    from: () => {
      fromCalled = true;
      throw new Error("non-atomic fallback must not run");
    },
  };
}

const asRateLimitDb = (db: unknown) =>
  db as Parameters<typeof checkAndIncrementIpRateLimit>[0];

Deno.test("rate limit: PostgREST table result uses the returned count", async () => {
  const db = rateLimitDb({ data: [{ count: 11 }], error: null });
  const result = await checkAndIncrementIpRateLimit(
    asRateLimitDb(db),
    "192.0.2.1",
    "picks",
    10,
  );
  assertEquals(result.allowed, false);
  assertEquals(result.count, 11);
  assertEquals(result.remaining, 0);
  assertEquals(result.retryAfter, 60);
});

Deno.test("rate limit: object result remains compatible", async () => {
  const db = rateLimitDb({ data: { count: 2 }, error: null });
  const result = await checkAndIncrementIpRateLimit(
    asRateLimitDb(db),
    "192.0.2.1",
    "regions",
    60,
  );
  assertEquals(result.allowed, true);
  assertEquals(result.count, 2);
  assertEquals(result.remaining, 58);
});

Deno.test("rate limit: RPC error fails closed without non-atomic fallback", async () => {
  const db = rateLimitDb({
    data: null,
    error: { message: "connection refused" },
  });
  await assertRejects(
    () =>
      checkAndIncrementIpRateLimit(
        asRateLimitDb(db),
        "192.0.2.1",
        "catalog",
        60,
      ),
    RateLimitUnavailableError,
  );
  assertEquals(db.fromCalled, false);
});

Deno.test("rate limit: rejected RPC request fails closed", async () => {
  const db = {
    rpc: () => Promise.reject(new Error("network unavailable")),
  };
  await assertRejects(
    () =>
      checkAndIncrementIpRateLimit(
        asRateLimitDb(db),
        "192.0.2.1",
        "catalog",
        60,
      ),
    RateLimitUnavailableError,
  );
});

Deno.test("rate limit: malformed RPC data fails closed", async () => {
  const db = rateLimitDb({ data: [], error: null });
  await assertRejects(
    () =>
      checkAndIncrementIpRateLimit(
        asRateLimitDb(db),
        "192.0.2.1",
        "regions",
        60,
      ),
    RateLimitUnavailableError,
  );
});

Deno.test("rate limit: v1 HTTP layer maps counter failure to retryable 503", async () => {
  const db = rateLimitDb({
    data: null,
    error: { message: "database unavailable" },
  });
  const error = await assertRejects(
    () =>
      enforceRateLimit(
        asRateLimitDb(db),
        new Request("http://x/v1"),
        "v1-picks",
      ),
    HttpError,
  ) as HttpError;
  assertEquals(error.status, 503);
  assertEquals(error.code, "rate_limit_unavailable");
  assertEquals(error.headers["Retry-After"], "5");
  assertEquals(db.fromCalled, false);
});

Deno.test("rate limit: unavailable response is retryable 503", async () => {
  const response = rateLimitUnavailableResponse(new Request("http://x"));
  assertEquals(response.status, 503);
  assertEquals(response.headers.get("Retry-After"), "5");
  assertEquals((await response.json()).error, "rate_limit_unavailable");
});

Deno.test("назва кожного ендпоінта з лімітом проходить CHECK таблиці ip_rate_limit (інакше 503 на кожен запит)", () => {
  // Той самий шаблон, що в міграції 20261126100000_ip_rate_limit_v1_endpoints.sql.
  const allowed = /^[a-z0-9][a-z0-9-]{0,63}$/;
  for (const endpoint of [...Object.keys(V1_RATE_LIMITS), ...Object.keys(IP_RATE_LIMITS)]) {
    if (!allowed.test(endpoint)) throw new Error(`ендпоінт «${endpoint}» не пройде CHECK ip_rate_limit`);
  }
});

Deno.test("ліміт зі входом: людина не платить за сусідів по IP; адреса має свою стелю", async () => {
  const counts = new Map<string, number>();
  const db = {
    rpc: (_fn: string, p: Record<string, unknown>) => {
      const count = (counts.get(p.p_ip as string) ?? 0) + 1;
      counts.set(p.p_ip as string, count);
      return Promise.resolve({ data: [{ count }], error: null });
    },
  };
  let verified = 0;
  const call = (who: string) =>
    requireLimitedUser(
      asRateLimitDb(db as unknown as ReturnType<typeof rateLimitDb>),
      new Request("http://x/v1", { headers: { Authorization: `Bearer ${who}`, "x-forwarded-for": "192.0.2.7" } }),
      (jwt) => {
        verified++;
        return Promise.resolve(jwt === "bad" ? null : { id: jwt, isAnonymous: true });
      },
      "v1-quiz",
    );
  const limit = V1_RATE_LIMITS["v1-quiz"];
  for (let i = 0; i < limit; i++) assertEquals((await call("a")).id, "a");
  const mine = await assertRejects(() => call("a"), HttpError) as HttpError;
  assertEquals([mine.status, mine.code, mine.headers["Retry-After"]].join(), "429,rate_limited,60");
  assertEquals((await call("b")).id, "b"); // та сама адреса, інша людина

  // недійсні токени вичерпують стелю адреси; далі до перевірки токена не доходить
  while ((counts.get("192.0.2.7") ?? 0) < limit * SHARED_IP_FACTOR) await assertRejects(() => call("bad"), HttpError);
  const before = verified;
  assertEquals((await assertRejects(() => call("c"), HttpError) as HttpError).status, 429);
  assertEquals(verified, before);
});

Deno.test("rate limit: malformed count types or multiple rows fail closed", async () => {
  for (const data of [
    [{ count: true }], [{ count: "1" }], [{ count: [1] }],
    [{ count: 1 }, { count: 2 }], { count: {} },
  ]) {
    const db = rateLimitDb({ data, error: null });
    await assertRejects(() => checkAndIncrementIpRateLimit(
      asRateLimitDb(db), "192.0.2.1", "regions", 60,
    ), RateLimitUnavailableError);
  }
});
