// Local synthetic fixtures only; not connected to RevenueCat.
import {
  authenticateWebhook,
  BillingError,
  fetchSubscription,
  type ProviderConfig,
  selectSubscription,
} from "./revenuecat.ts";
const user = "10000000-0000-4000-8000-000000000001";
const other = "10000000-0000-4000-8000-000000000002";
const now = 1798473600000;
const config: ProviderConfig = {
  apiKey: "fixture-key",
  projectId: "proj_fixture",
  entitlementId: "ent_fixture",
  productIds: ["prod_season", "prod_year"],
};
const equal = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) {
    throw new Error("assertion failed");
  }
};
async function rejects(fn: () => unknown, status: number) {
  try {
    await fn();
  } catch (e) {
    equal(e instanceof BillingError && e.status, status);
    return;
  }
  throw new Error("expected rejection");
}
const list = (items: unknown[], next_page: string | null = null) => ({
  object: "list",
  items,
  next_page,
});
const row = (extra: Record<string, unknown> = {}) => ({
  object: "subscription",
  customer_id: user,
  original_customer_id: user,
  environment: "production",
  store: "play_store",
  ownership: "purchased",
  product_id: "prod_year",
  gives_access: true,
  pending_payment: false,
  status: "active",
  auto_renewal_status: "will_renew",
  ends_at: now + 3600000,
  entitlements: list([{
    id: "ent_fixture",
    project_id: "proj_fixture",
    state: "active",
  }]),
  ...extra,
});
const choose = (rows: unknown[]) =>
  selectSubscription(rows, user, config, "production", now);
Deno.test("RevenueCat: active, canceled renewal, grace, expired and denied states", () => {
  equal(choose([row()]).state, "active");
  equal(
    choose([row({ auto_renewal_status: "will_not_renew" })]).willRenew,
    false,
  );
  equal(
    choose([row({ status: "in_grace_period", pending_payment: true })]).state,
    "grace_period",
  );
  equal(
    choose([
      row({ status: "incomplete", pending_payment: true, gives_access: false }),
    ]).state,
    "pending",
  );
  equal(
    choose([row({ status: "in_billing_retry", gives_access: false })]).state,
    "account_hold",
  );
  equal(
    choose([row({ status: "paused", gives_access: false, ends_at: null })])
      .state,
    "paused",
  );
  equal(
    choose([row({ status: "expired", gives_access: false, ends_at: now - 1 })])
      .state,
    "expired",
  );
  equal(choose([row({ gives_access: false })]).state, "revoked");
  equal(
    choose([
      row({ gives_access: false }),
      row({ status: "active", product_id: "prod_season" }),
    ]).state,
    "active",
  );
});
Deno.test("RevenueCat: only explicitly configured products, environment, owner, entitlement and Play Store", () => {
  for (
    const wrong of [
      { customer_id: other },
      { original_customer_id: other },
      { environment: "sandbox" },
      { ownership: "family_shared" },
      { store: "promotional" },
      { product_id: "other" },
      {
        entitlements: list([{
          id: "other",
          project_id: config.projectId,
          state: "active",
        }]),
      },
      {
        entitlements: list([{
          id: config.entitlementId,
          project_id: "other",
          state: "active",
        }]),
      },
    ]
  ) equal(choose([row(wrong)]).state, "expired");
  equal(choose([]).state, "expired");
});
Deno.test("RevenueCat: missing/invalid or ambiguous provider state must not overwrite database", async () => {
  for (
    const invalid of [
      { ends_at: null },
      { ends_at: now - 1 },
      { gives_access: "true" },
      { status: "new-state" },
      { entitlements: list([], "next") },
    ]
  ) await rejects(() => choose([row(invalid)]), 503);
  for (const code of [401, 404, 429, 500]) {
    await rejects(
      () =>
        fetchSubscription(
          user,
          config,
          "production",
          () => Promise.resolve(new Response("", { status: code })),
        ),
      503,
    );
  }
  await rejects(
    () =>
      fetchSubscription(user, config, "production", () =>
        Promise.resolve(
          Response.json(list([], "https://elsewhere.invalid/path")),
        )),
    503,
  );
});
Deno.test("RevenueCat: complete pagination with fixed API origin and no redirects", async () => {
  let count = 0;
  const snapshot = await fetchSubscription(
    user,
    config,
    "production",
    (url, init) => {
      const u = new URL(String(url));
      equal(u.origin, "https://api.revenuecat.com");
      equal(u.searchParams.get("environment"), "production");
      equal(init?.redirect, "error");
      count++;
      return Promise.resolve(Response.json(
        count === 1
          ? list([], u.pathname + "?starting_after=fixture")
          : list([row()]),
      ));
    },
    now,
  );
  equal(count, 2);
  equal(snapshot.state, "active");
});
const payload = JSON.stringify({
  event: {
    id: "10000000-0000-4000-8000-000000000003",
    type: "TRANSFER",
    environment: "PRODUCTION",
    event_timestamp_ms: now,
    transferred_from: [user],
    transferred_to: [other],
    aliases: ["not-a-uuid", user],
  },
});
async function signed(
  body: string,
  opts: {
    timestamp?: number;
    auth?: string;
    mutate?: string;
    signature?: string;
    type?: string;
    method?: string;
  } = {},
) {
  const t = opts.timestamp ?? Math.floor(now / 1000);
  const enc = new TextEncoder();
  const k = await crypto.subtle.importKey(
    "raw",
    enc.encode("fixture-hmac"),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const bytes = new Uint8Array(
    await crypto.subtle.sign("HMAC", k, enc.encode(t + "." + body)),
  );
  const hex = Array.from(bytes, (x) => x.toString(16).padStart(2, "0")).join(
    "",
  );
  return new Request("http://localhost/", {
    method: opts.method ?? "POST",
    headers: {
      authorization: opts.auth ?? "fixture-auth",
      "content-type": opts.type ?? "application/json",
      "x-revenuecat-webhook-signature": opts.signature ??
        "t=" + t + ",v1=" + hex,
    },
    body: opts.mutate ?? body,
  });
}
const authenticate = (req: Request) =>
  authenticateWebhook(req, "fixture-auth", "fixture-hmac", now);
Deno.test("Webhook: authentic raw bytes and deduplicated UUIDs, no payment payload", async () => {
  const result = await authenticate(await signed(payload));
  equal(result.users, [user, other]);
  equal(result.type, "TRANSFER");
  equal(Object.keys(result).sort(), [
    "environment",
    "eventAt",
    "id",
    "type",
    "users",
  ]);
  equal(
    (await authenticate(
      await signed(payload.replace("TRANSFER", "FUTURE_EVENT")),
    )).type,
    "FUTURE_EVENT",
  );
});
Deno.test("Webhook: both authentication mechanisms, replay, body size, JSON and media", async () => {
  await rejects(
    () => authenticateWebhook(new Request("http://localhost/"), "", "", now),
    503,
  );
  await rejects(
    async () => authenticate(await signed(payload, { auth: "wrong" })),
    401,
  );
  await rejects(
    async () => authenticate(await signed(payload, { signature: "" })),
    401,
  );
  await rejects(
    async () =>
      authenticate(
        await signed(payload, { timestamp: Math.floor(now / 1000) - 301 }),
      ),
    401,
  );
  await rejects(
    async () => authenticate(await signed(payload, { mutate: payload + " " })),
    401,
  );
  await rejects(
    async () => authenticate(await signed(payload, { type: "text/plain" })),
    415,
  );
  await rejects(
    async () => authenticate(await signed("x".repeat(128 * 1024 + 1))),
    413,
  );
  await rejects(async () => authenticate(await signed("not JSON")), 400);
});

Deno.test("RevenueCat: affirmative paid access survives pending renewal, but negative pending does not", () => {
  equal(choose([row({ pending_payment: true })]).state, "active");
  for (const product_id of ["prod_year", "prod_season"]) {
    equal(
      choose([
        row({ gives_access: false, status: "expired", ends_at: now - 1 }),
        row({
          product_id,
          gives_access: false,
          pending_payment: true,
          status: "incomplete",
          ends_at: null,
          entitlements: list([]),
        }),
      ]).state,
      "pending",
    );
  }
});

Deno.test("RevenueCat: an unresolved purchase is not hidden by an older finished one", () => {
  const past = row({
    status: "expired",
    gives_access: false,
    ends_at: now + 9000000,
  });
  const on = (status: string) => row({ status, gives_access: false, ends_at: now - 1000 });
  equal(choose([past, on("in_billing_retry")]).state, "account_hold");
  equal(choose([past, on("paused")]).state, "paused");
  equal(choose([on("paused"), on("in_billing_retry")]).state, "account_hold");
  equal(choose([on("in_billing_retry"), row()]).state, "active");
});

Deno.test("RevenueCat: a paused or retried purchase without an active entitlement still waits, without rights", () => {
  const entitlement = (state: string) =>
    list([{ id: "ent_fixture", project_id: "proj_fixture", state }]);
  for (const entitlements of [list([]), entitlement("inactive")]) {
    const on = (status: string, gives_access = false) =>
      row({ status, gives_access, entitlements, ends_at: now - 1000 });
    equal(choose([on("in_billing_retry")]).state, "account_hold");
    equal(choose([on("paused")]).state, "paused");
    // even a contradictory answer never grants access without the entitlement
    equal(choose([on("paused", true)]).state, "paused");
    equal(choose([on("in_billing_retry", true)]).state, "account_hold");
    // a finished or unrelated purchase is still nothing to wait for
    equal(choose([on("expired")]).state, "expired");
    equal(choose([on("active", true)]).state, "expired");
    equal(choose([{ ...on("paused"), product_id: "prod_other" }]).state, "expired");
    equal(choose([{ ...on("paused"), customer_id: other }]).state, "expired");
  }
});

Deno.test("RevenueCat: all pages share one deadline; the reason is logged without private data", async () => {
  const logs: unknown[][] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => logs.push(args);
  try {
    let pages = 0;
    const started = Date.now();
    await rejects(() =>
      fetchSubscription(user, config, "production", (url, init) => {
        pages++;
        return new Promise((resolve, reject) => {
          const path = new URL(String(url)).pathname;
          const t = setTimeout(() => resolve(Response.json(list([], `${path}?starting_after=${pages}`))), 60);
          init?.signal?.addEventListener("abort", () => {
            clearTimeout(t);
            reject(init.signal!.reason);
          });
        });
      }, now, 100), 503);
    equal(pages < 5 && Date.now() - started < 1000, true);
    await rejects(() =>
      fetchSubscription(user, config, "production", () =>
        Promise.resolve(Response.json({ customer: user, key: config.apiKey }, { status: 401 })), now), 503);
    await rejects(() =>
      fetchSubscription(user, config, "production", () =>
        Promise.resolve(Response.json(list([row({ gives_access: "yes" })]))), now), 503);
  } finally {
    console.error = original;
  }
  equal(logs.map((l) => l[0]), [
    "[billing] provider read failed",
    "[billing] provider read failed",
    "[billing] provider answer rejected",
  ]);
  equal((logs[1][1] as { status?: number }).status, 401);
  const text = JSON.stringify(logs);
  equal([user, config.apiKey, "proj_fixture"].some((x) => text.includes(x)), false);
});
