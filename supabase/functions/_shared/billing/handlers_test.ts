import {
  type BillingDeps,
  handleBilling,
  handleBillingReconcile,
  handleRevenueCat,
  reconcile,
} from "./handlers.ts";
import { type Snapshot } from "./revenuecat.ts";
const A = "10000000-0000-4000-8000-000000000001",
  B = "10000000-0000-4000-8000-000000000002",
  L = "10000000-0000-4000-8000-000000000003";
const equal = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw Error("assertion failed");
};
const snapshot: Snapshot = {
  state: "active",
  validUntil: "2027-12-28T00:00:00Z",
  willRenew: true,
  productId: "prod_year",
  environment: "production",
};
function fixture(
  options: {
    guest?: boolean;
    unavailable?: boolean;
    busy?: boolean;
    configured?: boolean;
    limited?: boolean;
    dbError?: boolean;
  } = {},
) {
  const calls: Array<{ name: string; params: unknown }> = [];
  let paid = false;
  const status = () => ({
    registered: !options.guest,
    is_pro: paid,
    features: paid ? ["analysis_pro"] : [],
    sales_enabled: false,
    state: paid ? "active" : "expired",
    source: paid ? "revenuecat" : null,
    valid_until: paid ? snapshot.validUntil : null,
    will_renew: paid,
  });
  const deps: BillingDeps = {
    db: {
      rpc: (name, params) => {
        calls.push({ name, params });
        let data: unknown = null;
        if (name === "get_billing_status") data = status();
        if (name === "claim_billing_sync") {
          data = options.busy
            ? { status: "busy" }
            : { status: "claimed", lease_id: L, sandbox_allowed: false };
        }
        if (name === "finish_billing_sync") {
          if (options.dbError) {
            return Promise.resolve({
              data: null,
              error: "fixture unavailable",
            });
          }
          paid = params?.p_state === "active";
          data = true;
        }
        if (name === "billing_due_users") data = [A];
        if (name === "billing_health") {
          data = {
            pending_events: 0,
            older_than_10m: 0,
            late_active: 0,
            failing_jobs: 0,
          };
        }
        return Promise.resolve({ data, error: null });
      },
    },
    verify: () => Promise.resolve({ id: A, isAnonymous: !!options.guest }),
    provider: {
      apiKey: options.configured === false ? "" : "fixture-key",
      projectId: "proj",
      entitlementId: "ent",
      productIds: ["prod_year", "prod_season"],
    },
    webhookAuth: "fixture-auth",
    webhookSigning: "fixture-sign",
    serviceKeys: ["fixture-server"],
    lookup: (userId) => {
      calls.push({ name: "lookup", params: userId });
      return options.unavailable
        ? Promise.reject(Error("fixture unavailable"))
        : Promise.resolve(snapshot);
    },
    limit: () =>
      options.limited
        ? Promise.reject(new Error("fixture limit"))
        : Promise.resolve(),
  };
  return { deps, calls, setPaid: (p: boolean) => paid = p };
}
function req(path = "", body?: unknown, auth = true) {
  return new Request("https://example.test/functions/v1/v1-billing" + path, {
    method: path ? "POST" : "GET",
    headers: auth
      ? { authorization: "Bearer fixture", "content-type": "application/json" }
      : {},
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}
Deno.test("billing sync obtains only JWT owner, never request body", async () => {
  const f = fixture(),
    res = await handleBilling(
      req("/sync", {
        user_id: B,
        is_pro: true,
        product_id: "bad",
        valid_until: "2090-01-01",
      }),
      f.deps,
    );
  equal(res.status, 200);
  equal(res.headers.get("Cache-Control"), "no-store");
  equal(f.calls.find((x) => x.name === "lookup")?.params, A);
  const finish = f.calls.find((x) => x.name === "finish_billing_sync")
    ?.params as Record<string, unknown>;
  equal(finish.p_user_id, A);
  equal(finish.p_valid_until, snapshot.validUntil);
  equal(finish.p_product_id, snapshot.productId);
});
Deno.test("billing: free operation without secrets, no syncing guest or unauthenticated", async () => {
  const missing = fixture({ configured: false });
  const r = await handleBilling(req(), missing.deps);
  equal(r.status, 200);
  equal((await r.json()).data.sales_enabled, false);
  const guest = fixture({ guest: true });
  equal((await handleBilling(req("/sync", {}), guest.deps)).status, 403);
  equal(guest.calls.length, 0);
  const unauth = fixture();
  equal(
    (await handleBilling(req("/sync", {}, false), unauth.deps)).status,
    401,
  );
  equal(unauth.calls.length, 0);
});
Deno.test("billing: busy or failed verification preserves previously paid state", async () => {
  for (
    const o of [{ busy: true }, { unavailable: true }, { dbError: true }, {
      configured: false,
    }]
  ) {
    const f = fixture(o);
    f.setPaid(true);
    const r = await handleBilling(req("/sync", {}), f.deps);
    equal(r.status, 202);
    const data = (await r.json()).data;
    equal(data.sync_status, "checking");
    equal(data.is_pro, true);
  }
});
Deno.test("billing: failed upstream releases claim; no entitlement write", async () => {
  const f = fixture({ unavailable: true });
  let failed = false;
  try {
    await reconcile(A, f.deps);
  } catch {
    failed = true;
  }
  equal(failed, true);
  equal(f.calls.some((x) => x.name === "finish_billing_sync"), false);
  equal(f.calls.some((x) => x.name === "fail_billing_sync"), true);
});
Deno.test("billing cron is service-authenticated and never trusts request body", async () => {
  const f = fixture();
  const request = (secret: string) =>
    new Request("https://example.test/reconcile", {
      method: "POST",
      headers: { "x-mr-server-key": secret },
      body: JSON.stringify({ user_id: B }),
    });
  equal((await handleBillingReconcile(request("wrong"), f.deps)).status, 401);
  equal(f.calls.length, 0);
  equal(
    (await handleBillingReconcile(request("fixture-server"), f.deps)).status,
    200,
  );
  equal(f.calls.find((x) => x.name === "lookup")?.params, A);
});
async function webhook(id: string, users: string[], auth = "fixture-auth") {
  const body = JSON.stringify({
    event: {
      id,
      type: "TRANSFER",
      environment: "PRODUCTION",
      event_timestamp_ms: Date.now(),
      transferred_to: users,
      expiration_at_ms: Date.now() + 3600000,
      entitlement_ids: ["pro"],
    },
  });
  const t = Math.floor(Date.now() / 1000), enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    enc.encode("fixture-sign"),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign("HMAC", key, enc.encode(t + "." + body)),
  );
  const hex = [...sig].map((x) => x.toString(16).padStart(2, "0")).join("");
  return new Request("https://example.test/webhook", {
    method: "POST",
    headers: {
      authorization: auth,
      "content-type": "application/json",
      "x-revenuecat-webhook-signature": "t=" + t + ",v1=" + hex,
    },
    body,
  });
}
Deno.test("webhook event only queues known UUIDs; authoritative lack of access wins", async () => {
  const f = fixture();
  const original = f.deps.db.rpc.bind(f.deps.db);
  f.deps.db.rpc = (name, params) => {
    if (name === "enqueue_billing_event") {
      f.calls.push({ name, params });
      return Promise.resolve({ data: [A], error: null });
    }
    return original(name, params);
  };
  f.deps.lookup = (userId) => {
    equal(userId, A);
    return Promise.resolve({ ...snapshot, state: "expired", validUntil: null });
  };
  const wrong = await handleRevenueCat(
    await webhook("fixture-webhook", [A, B], "wrong"),
    f.deps,
  );
  equal(wrong.status, 401);
  equal(f.calls.length, 0);
  const r = await handleRevenueCat(
    await webhook("fixture-webhook", [A, B]),
    f.deps,
  );
  equal(r.status, 200);
  const finish = f.calls.find((x) => x.name === "finish_billing_sync")
    ?.params as Record<string, unknown>;
  equal(finish.p_user_id, A);
  equal(finish.p_state, "expired");
  equal(finish.p_valid_until, null);
});
Deno.test("webhook retry on DB failure, duplicate completed event avoids any provider lookup", async () => {
  const f = fixture();
  f.deps.db.rpc = (name) =>
    Promise.resolve({
      data: name === "enqueue_billing_event" ? [] : null,
      error: null,
    });
  f.deps.lookup = () => {
    throw Error("unexpected provider call");
  };
  equal(
    (await handleRevenueCat(await webhook("fixture-retry", [A]), f.deps))
      .status,
    200,
  );
  f.deps.db.rpc = () =>
    Promise.resolve({ data: null, error: "fixture unavailable" });
  equal(
    (await handleRevenueCat(await webhook("fixture-retry", [A]), f.deps))
      .status,
    503,
  );
});

Deno.test("profile badge is an implemented benefit, not a Free entitlement", async () => {
  const f = fixture();
  const response = await handleBilling(req(), f.deps);
  equal(response.status, 200);
  const data = (await response.json()).data;
  equal(data.features, []);
  equal(data.is_pro, false);
  equal(data.benefits.filter((b: {key:string}) => b.key === "badge_premium").length, 1);
});
