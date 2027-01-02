import {
  type BillingDeps,
  billingMode,
  handleBilling,
  handleBillingReconcile,
  handleRevenueCat,
  makeLimiter,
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
    staging?: boolean;
    allowed?: boolean;
    sandboxSales?: boolean;
    normalSales?: boolean;
    wrongEnvironment?: boolean;
  } = {},
) {
  const calls: Array<{ name: string; params: unknown }> = [];
  let paid = false;
  let lastState = "expired";
  const status = () => ({
    registered: !options.guest,
    is_pro: paid,
    features: paid ? ["analysis_pro"] : [],
    sales_enabled: options.normalSales === true,
    sandbox_allowed: options.allowed === true && !options.guest,
    sandbox_purchase_enabled: options.sandboxSales === true &&
      options.allowed === true && !options.guest,
    state: paid ? "active" : lastState,
    source: paid ? "revenuecat" : null,
    valid_until: paid ? snapshot.validUntil : null,
    will_renew: paid,
  });
  const deps: BillingDeps = {
    mode: options.staging ? "staging" : "production",
    db: {
      rpc: (name, params) => {
        calls.push({ name, params });
        let data: unknown = null;
        if (name === "get_billing_status") data = status();
        if (name === "billing_staging_users") {
          data = options.allowed && !options.guest ? [A] : [];
        }
        if (name === "claim_billing_sync") {
          data = options.busy ? { status: "busy" } : {
            status: "claimed",
            lease_id: L,
            sandbox_allowed: options.allowed === true,
          };
        }
        if (name === "finish_billing_sync") {
          if (options.dbError) {
            return Promise.resolve({
              data: null,
              error: "fixture unavailable",
            });
          }
          paid = params?.p_state === "active";
          lastState = String(params?.p_state);
          data = true;
        }
        if (
          name === "billing_due_users" || name === "billing_due_staging_users"
        ) data = [A];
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
    lookup: (userId, _config, environment) => {
      calls.push({ name: "environment", params: environment });
      calls.push({ name: "lookup", params: userId });
      return options.unavailable
        ? Promise.reject(Error("fixture unavailable"))
        : Promise.resolve({
          ...snapshot,
          environment: options.wrongEnvironment ? "production" : environment,
        });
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
async function webhook(
  id: string,
  users: string[],
  auth = "fixture-auth",
  environment = "PRODUCTION",
) {
  const body = JSON.stringify({
    event: {
      id,
      type: "TRANSFER",
      environment,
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
  equal(
    data.benefits.filter((b: { key: string }) => b.key === "badge_premium")
      .length,
    1,
  );
});

Deno.test("staging is explicit and bound to its configured project", () => {
  const ref = "abcdefghijklmnopqrst";
  const mode = (env: Record<string, string>) => billingMode((k) => env[k]);
  equal(mode({}), "production");
  equal(mode({ BILLING_STAGING_ONLY: "true" }), "invalid");
  equal(mode({ BILLING_STAGING_PROJECT_REF: ref }), "invalid");
  equal(
    mode({
      BILLING_STAGING_ONLY: "true",
      BILLING_STAGING_PROJECT_REF: ref,
      SUPABASE_URL: "https://other.supabase.co",
    }),
    "invalid",
  );
  equal(
    mode({
      BILLING_STAGING_ONLY: "true",
      BILLING_STAGING_PROJECT_REF: ref,
      SUPABASE_URL: `https://${ref}.supabase.co`,
    }),
    "staging",
  );
});
Deno.test("purchase gate: sandbox flag never enables production sales or unauthorized users", async () => {
  for (
    const [options, expected] of [
      [{ allowed: true, sandboxSales: true }, false],
      [{ staging: true, allowed: true, sandboxSales: true }, true],
      [{ staging: true, allowed: false, sandboxSales: true }, false],
      [{ staging: true, allowed: true, sandboxSales: false }, false],
      [
        { staging: true, allowed: true, sandboxSales: true, normalSales: true },
        false,
      ],
      [
        { staging: true, allowed: true, sandboxSales: true, guest: true },
        false,
      ],
      [
        { staging: true, allowed: true, sandboxSales: true, configured: false },
        false,
      ],
    ] as const
  ) {
    const f = fixture(options),
      status = (await (await handleBilling(req(), f.deps)).json()).data;
    equal(status.sales_enabled, expected);
    equal(status.can_buy, expected);
    equal("sandbox_allowed" in status, false);
  }
  const f = fixture({ normalSales: true, allowed: true, sandboxSales: true });
  f.deps.mode = "invalid";
  equal(
    (await (await handleBilling(req(), f.deps)).json()).data.can_buy,
    false,
  );
});
Deno.test("staging sync only fetches sandbox, refuses unallowlisted and production snapshots", async () => {
  const f = fixture({ staging: true, allowed: true, sandboxSales: false });
  equal((await handleBilling(req("/sync", {}), f.deps)).status, 200);
  equal(f.calls.filter((c) => c.name === "environment").map((c) => c.params), [
    "sandbox",
  ]);
  const denied = fixture({ staging: true, allowed: false });
  equal((await handleBilling(req("/sync", {}), denied.deps)).status, 403);
  equal(denied.calls.some((c) => c.name === "lookup"), false);
  const wrong = fixture({
    staging: true,
    allowed: true,
    wrongEnvironment: true,
  });
  equal((await handleBilling(req("/sync", {}), wrong.deps)).status, 202);
  equal(wrong.calls.some((c) => c.name === "finish_billing_sync"), false);
});
Deno.test("staging ignores a verified production webhook before queueing", async () => {
  const f = fixture({ staging: true, allowed: true });
  equal(
    (await handleRevenueCat(await webhook("fixture-production", [A]), f.deps))
      .status,
    200,
  );
  equal(f.calls.length, 0);
});

Deno.test("staging sandbox transfer filters targets and reconciles even when sales stopped", async () => {
  const f = fixture({ staging: true, allowed: true, sandboxSales: false });
  const original = f.deps.db.rpc.bind(f.deps.db);
  f.deps.db.rpc = (name, params) => {
    if (name === "enqueue_billing_event") {
      f.calls.push({ name, params });
      return Promise.resolve({ data: [A], error: null });
    }
    return original(name, params);
  };
  equal(
    (await handleRevenueCat(
      await webhook("fixture-sandbox", [A, B], "fixture-auth", "SANDBOX"),
      f.deps,
    )).status,
    200,
  );
  const queued = f.calls.find((x) => x.name === "enqueue_billing_event")
    ?.params as Record<string, unknown>;
  equal(queued.p_users, [A]);
  equal(f.calls.filter((x) => x.name === "environment").map((x) => x.params), [
    "sandbox",
  ]);
});

Deno.test("staging cron uses the allowlisted due queue and sandbox even with new sales disabled", async () => {
  const f = fixture({ staging: true, allowed: true, sandboxSales: false });
  const request = new Request("https://example.test/reconcile", {
    method: "POST",
    headers: { "x-mr-server-key": "fixture-server" },
  });
  equal((await handleBillingReconcile(request, f.deps)).status, 200);
  equal(f.calls.some((c) => c.name === "billing_due_staging_users"), true);
  equal(f.calls.some((c) => c.name === "billing_due_users"), false);
  equal(f.calls.filter((c) => c.name === "environment").map((c) => c.params), [
    "sandbox",
  ]);
});

Deno.test("billing: authoritative absence is distinguished from pending and failure", async () => {
  const f = fixture();
  f.deps.lookup = () =>
    Promise.resolve({ ...snapshot, state: "expired", validUntil: null });
  const r = await handleBilling(req("/sync", {}), f.deps);
  equal((await r.json()).data.sync_status, "confirmed_absent");
});

Deno.test("billing: explicit pending remains separate from upstream failure", async () => {
  const f = fixture();
  f.deps.lookup = () =>
    Promise.resolve({ ...snapshot, state: "pending", validUntil: null });
  const r = await handleBilling(req("/sync", {}), f.deps);
  equal(r.status, 202);
  equal((await r.json()).data.sync_status, "pending");
});
Deno.test("billing read and provider sync have independent throttles", async () => {
  const counts = new Map<string, number>();
  const db = {
    rpc: (_name: string, args: { p_endpoint: string }) => {
      const count = (counts.get(args.p_endpoint) ?? 0) + 1;
      counts.set(args.p_endpoint, count);
      return Promise.resolve({ data: [{ count }], error: null });
    },
  };
  const limit = makeLimiter(db as unknown as Parameters<typeof makeLimiter>[0]);
  for (let i = 0; i < 12; i++) await limit(req(), A);
  for (let i = 0; i < 2; i++) await limit(req("/sync", {}), A);
  equal(counts.get("v1-billing-read"), 12);
  equal(counts.get("v1-billing-sync"), 2);
});

Deno.test("billing: pending, hold and pause cannot start a second subscription", async () => {
  for (const state of ["pending", "account_hold", "paused"] as const) {
    const f = fixture({ normalSales: true });
    f.deps.lookup = () =>
      Promise.resolve({ ...snapshot, state, validUntil: null });
    const response = await handleBilling(req("/sync", {}), f.deps);
    equal(response.status, 202);
    const data = (await response.json()).data;
    equal(
      data.sync_status,
      state === "pending" ? "pending" : "confirmed_inactive",
    );
    equal(data.can_buy, false);
    const get = await handleBilling(req(), f.deps);
    equal((await get.json()).data.can_buy, false);
  }
});

Deno.test("billing cron drains a burst in one run and attempts each user once", async () => {
  const f = fixture();
  const original = f.deps.db.rpc.bind(f.deps.db);
  const queue = Array.from(
    { length: 100 },
    (_, i) => "10000000-0000-4000-8000-" + String(i + 1).padStart(12, "0"),
  );
  let at = 0;
  f.deps.db.rpc = (name, params) => {
    if (name === "billing_due_users") {
      const batch = queue.slice(at, at + 12);
      at += 12;
      // A job that stays due must not make the run loop forever.
      return Promise.resolve({
        data: batch.length ? batch : queue.slice(0, 12),
        error: null,
      });
    }
    return original(name, params);
  };
  const r = await handleBillingReconcile(
    new Request("https://example.test/reconcile", {
      method: "POST",
      headers: { "x-mr-server-key": "fixture-server" },
    }),
    f.deps,
  );
  equal((await r.json()).data.checked, 100);
  equal(f.calls.filter((x) => x.name === "lookup").length, 100);
});

Deno.test("billing: a database failure names the step in the log, not the person or the row", async () => {
  const logs: unknown[][] = [];
  const previous = console.error;
  console.error = (...args: unknown[]) => logs.push(args);
  try {
    const f = fixture();
    const original = f.deps.db.rpc.bind(f.deps.db);
    f.deps.db.rpc = (name, params) =>
      name === "get_billing_status"
        ? Promise.resolve({ data: null, error: { code: "42883", message: "private row detail" } })
        : original(name, params);
    equal((await handleBilling(req(), f.deps)).status, 503);
  } finally {
    console.error = previous;
  }
  equal(logs, [["[billing] get_billing_status failed", { code: "42883" }]]);
});

Deno.test("billing cron: a slow provider stops new batches; the rest stays due for the next run", async () => {
  const f = fixture();
  const original = f.deps.db.rpc.bind(f.deps.db);
  let at = 0;
  f.deps.db.rpc = (name, params) => {
    if (name !== "billing_due_users") return original(name, params);
    const data = Array.from({ length: 12 }, () => "10000000-0000-4000-8000-" + String(++at).padStart(12, "0"));
    return Promise.resolve({ data, error: null });
  };
  const lookup = f.deps.lookup!;
  f.deps.lookup = async (...args: Parameters<typeof lookup>) => {
    await new Promise((resolve) => setTimeout(resolve, 60));
    return await lookup(...args);
  };
  const r = await handleBillingReconcile(
    new Request("https://example.test/reconcile", {
      method: "POST",
      headers: { "x-mr-server-key": "fixture-server" },
    }),
    f.deps,
    { admitMs: 50, workMs: 5_000, answerMs: 6_000 },
  );
  equal((await r.json()).data.checked, 12);
});

Deno.test("billing cron: a slow database and provider cannot outlive the run; unfinished syncs stay due, never expired", async () => {
  for (const slow of ["claim_billing_sync", "lookup", "finish_billing_sync", "fail_billing_sync"]) {
    const f = fixture();
    const original = f.deps.db.rpc.bind(f.deps.db);
    const lookup = f.deps.lookup!;
    const open = new Set<ReturnType<typeof setTimeout>>();
    /** Far longer than the run may take. */
    const stuck = () => new Promise<void>((resolve) => open.add(setTimeout(resolve, 60_000)));
    const queue = Array.from({ length: 120 }, (_, i) => "10000000-0000-4000-8000-" + String(i + 1).padStart(12, "0"));
    let at = 0;
    f.deps.db.rpc = async (name, params) => {
      if (name === "billing_due_users") {
        at += 12;
        return { data: queue.slice(at - 12, at), error: null };
      }
      if (name === slow) await stuck();
      return await original(name, params);
    };
    f.deps.lookup = async (...args: Parameters<typeof lookup>) => {
      if (slow === "lookup") await stuck();
      if (slow === "fail_billing_sync") throw new Error("provider down");
      return await lookup(...args);
    };
    const started = Date.now();
    const r = await handleBillingReconcile(
      new Request("https://example.test/reconcile", { method: "POST", headers: { "x-mr-server-key": "fixture-server" } }),
      f.deps,
      { admitMs: 100, workMs: 200, answerMs: 1_500 },
    );
    if (Date.now() - started > 1_400) throw Error("the run outlived its limit: " + slow);
    const data = (await r.json()).data;
    // The health answer still arrives, and the jobs are reported as unfinished.
    equal([r.status, data.checked, data.failed], [200, 12, 12]);
    if (f.calls.some((c) => c.name === "finish_billing_sync")) throw Error("an unfinished sync was written: " + slow);
    open.forEach(clearTimeout);
  }
});

Deno.test("billing cron: the schedule is answered before the sync; a stranger starts nothing; a failure is only logged", async () => {
  const work: Promise<void>[] = [];
  const request = (secret = "fixture-server") =>
    new Request("https://example.test/reconcile", {
      method: "POST",
      headers: { "x-mr-server-key": secret, "x-mr-background": "1" },
    });
  const f = fixture();
  f.deps.background = (w) => void work.push(w);
  let open = () => {};
  const gate = new Promise<void>((resolve) => open = resolve);
  const lookup = f.deps.lookup!;
  f.deps.lookup = async (...args: Parameters<typeof lookup>) => {
    await gate;
    return await lookup(...args);
  };
  equal((await handleBillingReconcile(request("wrong"), f.deps)).status, 401);
  equal([work.length, f.calls.length], [0, 0]);
  const r = await handleBillingReconcile(request(), f.deps);
  equal([r.status, (await r.json()).data, work.length], [202, { started: true }, 1]);
  equal(f.calls.some((c) => c.name === "finish_billing_sync"), false);
  open();
  await work[0];
  equal(f.calls.some((c) => c.name === "finish_billing_sync"), true);

  // No store configured: a plain answer at once, nothing runs in the background.
  const off = fixture();
  off.deps.background = (w) => void work.push(w);
  off.deps.provider = {} as typeof off.deps.provider;
  const noop = await handleBillingReconcile(request(), off.deps);
  equal([noop.status, (await noop.json()).data, work.length, off.calls.length], [200, { configured: false }, 1, 0]);

  const broken = fixture();
  broken.deps.background = (w) => void work.push(w);
  broken.deps.db.rpc = () => Promise.resolve({ data: null, error: { code: "42883", message: "private row detail" } });
  const logs: unknown[][] = [];
  const previous = console.error;
  console.error = (...args: unknown[]) => logs.push(args);
  try {
    equal((await handleBillingReconcile(request(), broken.deps)).status, 202);
    await work[1];
  } finally {
    console.error = previous;
  }
  equal(logs.map((x) => x[0]), ["[billing] billing_due_users failed", "[billing-reconcile] background failed:"]);
  equal(JSON.stringify(logs).includes("private"), false);
});
