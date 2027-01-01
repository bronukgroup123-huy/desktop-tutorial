// Orchestration only: provider reads + database-owned leases and transactions.
import { type SupabaseClient } from "npm:@supabase/supabase-js@2.121.0";
import { logProviderFailure } from "../log-safe.ts";
import { fail, ok, requireUser, type TokenVerifier } from "../http.ts";
import { checkAndIncrementIpRateLimit, getClientIp } from "../rate-limit.ts";
import { answerFirst, type Background } from "../v1/background.ts";
import {
  authenticateWebhook,
  BillingError,
  fetchSubscription,
  isUuid,
  type ProviderConfig,
  providerConfigured,
  sameSecret,
  type Snapshot,
} from "./revenuecat.ts";

const headers = { "Cache-Control": "no-store" };
interface Db {
  rpc(
    name: string,
    params?: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
}
export interface BillingDeps {
  db: Db;
  verify: TokenVerifier;
  provider: ProviderConfig;
  webhookAuth: string;
  webhookSigning: string;
  serviceKeys: string[];
  mode?: "production" | "staging" | "invalid";
  lookup?: typeof fetchSubscription;
  limit?: (req: Request, userId?: string) => Promise<void>;
  /** The database schedule gets its answer at once; the sync continues after it. */
  background?: Background;
}
const unavailable = () => new BillingError(503, "billing_unavailable");
const obj = (x: unknown) => {
  if (typeof x !== "object" || !x || Array.isArray(x)) throw unavailable();
  return x as Record<string, unknown>;
};
async function rpc(db: Db, name: string, params?: Record<string, unknown>) {
  try {
    const { data, error } = await db.rpc(name, params);
    if (error) throw error;
    return data;
  } catch (e) {
    // The client sees one stable code; the log keeps which step failed and its safe code.
    logProviderFailure("error", `[billing] ${name} failed`, e);
    throw unavailable();
  }
}
/**
 * No step may outlive the caller that waits for it: after `until` (or `STEP_MS` for a single step) it is reported as
 * failed. An unfinished sync stays in the durable queue and its lease expires, so it is retried, never written as expired.
 */
function withDeadline(d: BillingDeps, until: number): BillingDeps {
  const bounded = async <T>(work: () => PromiseLike<T>): Promise<T> => {
    const left = Math.min(until - Date.now(), STEP_MS);
    if (left <= 0) throw unavailable();
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      return await Promise.race([
        work(),
        new Promise<never>((_, reject) => {
          timer = setTimeout(() => reject(new DOMException("deadline", "TimeoutError")), left);
        }),
      ]);
    } finally {
      clearTimeout(timer);
    }
  };
  const load = d.lookup ?? fetchSubscription;
  return {
    ...d,
    db: { rpc: (name, params) => bounded(() => d.db.rpc(name, params)) },
    lookup: (...args) => bounded(() => load(...args)),
  };
}
// Explicit project-bound staging marker; never set by production deploy.yml.
export function billingMode(
  get: (k: string) => string | undefined,
): NonNullable<BillingDeps["mode"]> {
  const enabled = get("BILLING_STAGING_ONLY"),
    ref = get("BILLING_STAGING_PROJECT_REF");
  if (!enabled && !ref) return "production";
  if (enabled !== "true" || !ref || !/^[a-z0-9]{20}$/.test(ref)) {
    return "invalid";
  }
  return get("SUPABASE_URL")?.replace(/\/$/, "") ===
      `https://${ref}.supabase.co`
    ? "staging"
    : "invalid";
}
async function stagingUsers(
  d: BillingDeps,
  users: string[],
): Promise<string[]> {
  const result = await rpc(d.db, "billing_staging_users", { p_users: users });
  if (
    !Array.isArray(result) ||
    result.some((x) => !isUuid(x) || !users.includes(x))
  ) throw unavailable();
  return result;
}
export function providerFromEnv(
  get: (k: string) => string | undefined,
): ProviderConfig {
  return {
    apiKey: get("REVENUECAT_API_KEY") ?? "",
    projectId: get("REVENUECAT_PROJECT_ID") ?? "",
    entitlementId: get("REVENUECAT_ENTITLEMENT_ID") ?? "",
    productIds: (get("REVENUECAT_PRODUCT_IDS") ?? "").split(",").map((x) =>
      x.trim()
    ).filter(Boolean),
  };
}
export function makeLimiter(db: SupabaseClient) {
  return async (req: Request, userId?: string) => {
    try {
      const sync = req.method === "POST";
      const r = await checkAndIncrementIpRateLimit(
        db,
        userId ? "user:" + userId : getClientIp(req),
        sync ? "v1-billing-sync" : "v1-billing-read",
        userId ? (sync ? 6 : 30) : (sync ? 60 : 300),
      );
      if (!r.allowed) throw new BillingError(429, "rate_limited");
    } catch (e) {
      if (e instanceof BillingError) throw e;
      throw unavailable();
    }
  };
}
const active = (s: Snapshot) =>
  s.state === "active" || s.state === "grace_period";
type ReconcileResult =
  | "confirmed"
  | "confirmed_absent"
  | "confirmed_pending"
  | "confirmed_inactive"
  | "busy"
  | "not_registered"
  | "not_allowed";
const completedSync = (result: ReconcileResult) =>
  result === "confirmed" || result === "confirmed_absent" ||
  result === "confirmed_pending" || result === "confirmed_inactive";
export async function reconcile(
  userId: string,
  d: BillingDeps,
): Promise<ReconcileResult> {
  if (d.mode === "invalid" || !providerConfigured(d.provider)) {
    throw unavailable();
  }
  if (
    d.mode === "staging" && !(await stagingUsers(d, [userId])).includes(userId)
  ) return "not_allowed";
  const claim = obj(
    await rpc(d.db, "claim_billing_sync", { p_user_id: userId }),
  );
  if (claim.status === "busy" || claim.status === "not_registered") {
    return claim.status;
  }
  if (
    claim.status !== "claimed" || !isUuid(claim.lease_id) ||
    typeof claim.sandbox_allowed !== "boolean"
  ) throw unavailable();
  const lease = claim.lease_id;
  try {
    const load = d.lookup ?? fetchSubscription;
    if (d.mode === "staging" && !claim.sandbox_allowed) throw unavailable();
    let snapshot = await load(
      userId,
      d.provider,
      d.mode === "staging" ? "sandbox" : "production",
    );
    if (d.mode === "staging" && snapshot.environment !== "sandbox") {
      throw unavailable();
    }
    if (d.mode !== "staging" && claim.sandbox_allowed && !active(snapshot)) {
      const test = await load(userId, d.provider, "sandbox");
      if (
        active(test) ||
        (test.state === "pending" && snapshot.state !== "pending")
      ) {
        snapshot = test;
      }
    }
    if (
      await rpc(d.db, "finish_billing_sync", {
        p_user_id: userId,
        p_lease: lease,
        p_state: snapshot.state,
        p_valid_until: snapshot.validUntil,
        p_will_renew: snapshot.willRenew,
        p_product_id: snapshot.productId,
        p_environment: snapshot.environment,
      }) !== true
    ) throw unavailable();
    return active(snapshot)
      ? "confirmed"
      : snapshot.state === "pending"
      ? "confirmed_pending"
      : snapshot.state === "account_hold" || snapshot.state === "paused"
      ? "confirmed_inactive"
      : "confirmed_absent";
  } catch {
    // A failed upstream read cannot overwrite an existing paid grant.
    try {
      await rpc(d.db, "fail_billing_sync", {
        p_user_id: userId,
        p_lease: lease,
      });
    } catch { /* lease expires and cron retries */ }
    throw unavailable();
  }
}
async function userStatus(userId: string, d: BillingDeps) {
  const s = obj(await rpc(d.db, "get_billing_status", { p_user_id: userId }));
  if (
    typeof s.registered !== "boolean" || typeof s.is_pro !== "boolean" ||
    typeof s.sales_enabled !== "boolean" ||
    !Array.isArray(s.features) || s.features.some((x) => typeof x !== "string")
  ) throw unavailable();
  const testMode = d.mode === "staging";
  const testAllowed = testMode && s.registered && s.sandbox_allowed === true;
  const sales = d.mode !== "invalid" &&
    (testMode
      ? testAllowed && s.sandbox_purchase_enabled === true &&
        s.sales_enabled === false
      : s.sales_enabled) &&
    providerConfigured(d.provider) && !!d.webhookAuth && !!d.webhookSigning;
  // Internal settings are not returned to clients.
  const {
    sandbox_allowed: _allow,
    sandbox_purchase_enabled: _enabled,
    ...publicStatus
  } = s;
  const unresolved = ["pending", "account_hold", "paused"].includes(
    String(s.state),
  );
  const canBuy = sales && s.registered && !s.is_pro && !unresolved;
  return {
    ...publicStatus,
    billing_test_mode: testMode,
    billing_test_allowed: testAllowed,
    is_pro: s.is_pro,
    registered: s.registered,
    features: s.features,
    sales_enabled: sales,
    can_buy: canBuy,
    buy_reason: !s.registered
      ? "registration_required"
      : s.is_pro
      ? "already_pro"
      : !sales
      ? "sales_disabled"
      : unresolved
      ? "purchase_unresolved"
      : null,
    management_url: "https://play.google.com/store/account/subscriptions",
    benefits: [
      {
        key: "analysis_pro",
        label: "До трьох ділянок, 10 × 10 км, 10 аналізів на добу",
      },
      { key: "forecast_extended", label: "Прогноз на 7 днів" },
      { key: "week_animation", label: "Анімація тижня" },
      { key: "wave_alerts", label: "Сповіщення про грибні хвилі" },
      { key: "guardians_3", label: "До трьох Наглядачів" },
      { key: "region_change_once", label: "Одна додаткова зміна області" },
      { key: "picks_pro_limit", label: "До 15 приватних точок" },
      { key: "second_region", label: "Дві області й дві офлайн карти" },
      { key: "badge_premium", label: "Золотий значок Pro у профілі" },
      { key: "compare_areas", label: "Порівняння ділянок" },
      { key: "weather_maps", label: "Розширена погода та карти ділянки" },
      { key: "gpx_tracks", label: "GPX і архів походів на 30 днів" },
      { key: "map_all_ukraine", label: "Вся Україна: огляд меж областей" },
    ],
  };
}
function responseErr(req: Request, e: unknown) {
  if (e instanceof BillingError) {
    return fail(e.code, e.status, req, undefined, headers);
  }
  // All provider/DB errors are reduced to a stable code; never log raw exception.
  return fail(
    "billing_unavailable",
    503,
    req,
    "Не вдалося перевірити оплату. Спробуйте ще раз.",
    headers,
  );
}
export async function handleBilling(
  req: Request,
  d: BillingDeps,
): Promise<Response> {
  try {
    const path = new URL(req.url).pathname.replace(/\/$/, "");
    const sync = path.endsWith("/v1-billing/sync");
    if (!sync && !path.endsWith("/v1-billing")) {
      throw new BillingError(404, "not_found");
    }
    if (req.method !== (sync ? "POST" : "GET")) {
      throw new BillingError(405, "method_not_allowed");
    }
    await d.limit?.(req);
    // Existing Auth verifier receives only the bearer token, never a UUID from a body.
    const user = await requireUser(req, d.verify);
    await d.limit?.(req, user.id);
    if (!sync) return ok(await userStatus(user.id, d), req, 200, headers);
    if (user.isAnonymous) throw new BillingError(403, "registration_required");
    // Body is intentionally ignored. Only authenticated UUID is used. No user input selects product or date.
    let result: ReconcileResult;
    try {
      result = await reconcile(user.id, d);
    } catch {
      // No provider configuration or outage: retain confirmed rights. Client polls instead of repeating a purchase.
      const status = await userStatus(user.id, d);
      return ok({ ...status, sync_status: "checking" }, req, 202, headers);
    }
    if (result === "not_allowed") {
      throw new BillingError(403, "billing_test_not_allowed");
    }
    if (result === "not_registered") {
      throw new BillingError(403, "registration_required");
    }
    const status = await userStatus(user.id, d);
    const checked = result === "confirmed" && status.is_pro;
    const syncStatus = checked
      ? "confirmed"
      : result === "confirmed_absent"
      ? "confirmed_absent"
      : result === "confirmed_pending"
      ? "pending"
      : result === "confirmed_inactive"
      ? "confirmed_inactive"
      : "checking";
    return ok(
      { ...status, sync_status: syncStatus },
      req,
      syncStatus === "confirmed" || syncStatus === "confirmed_absent"
        ? 200
        : 202,
      headers,
    );
  } catch (e) {
    // preserve existing requireUser's safe status (avoid leaking upstream diagnostics)
    if (
      e instanceof Error && e.name === "HttpError" && "status" in e &&
      "code" in e && typeof e.status === "number" && typeof e.code === "string"
    ) {
      return fail(e.code, e.status, req, undefined, headers);
    }
    return responseErr(req, e);
  }
}
export async function handleRevenueCat(
  req: Request,
  deps: BillingDeps,
): Promise<Response> {
  // The provider gives up waiting after a minute; the durable queue finishes what was left.
  const d = withDeadline(deps, Date.now() + RECONCILE_LIMITS.answerMs);
  try {
    const e = await authenticateWebhook(req, d.webhookAuth, d.webhookSigning);
    if (d.mode === "invalid" || !providerConfigured(d.provider)) {
      throw unavailable();
    }
    // Production events cannot enter the isolated staging queue. Unknown event types
    // are only a signal; the authoritative query is sandbox-only.
    if (d.mode === "staging" && e.environment === "production") {
      return ok({ received: true }, req, 200, headers);
    }
    const targets = d.mode === "staging"
      ? await stagingUsers(d, e.users)
      : e.users;
    const users = await rpc(d.db, "enqueue_billing_event", {
      p_event_id: e.id,
      p_event_type: e.type,
      p_environment: e.environment,
      p_event_at: e.eventAt,
      p_users: targets,
    });
    if (!Array.isArray(users) || users.some((x) => !isUuid(x))) {
      throw unavailable();
    }
    // Cap work per request; outstanding durable queue is processed by cron/retries.
    const results = await Promise.allSettled(
      users.slice(0, 8).map((u) => reconcile(u, d)),
    );
    if (
      users.length > 8 ||
      results.some((r) => r.status === "rejected" || !completedSync(r.value))
    ) throw unavailable();
    return ok({ received: true }, req, 200, headers);
  } catch (e) {
    return responseErr(req, e);
  }
}
/**
 * The cron request itself times out after 50 seconds. No new batch starts after `admitMs`; whatever still runs at
 * `workMs` is left for the next run, and the rest of the time is for the health figures and the answer.
 */
const RECONCILE_LIMITS = { admitMs: 25_000, workMs: 42_000, answerMs: 47_000 };
/** One database or provider step; the provider client has its own, shorter limit. */
const STEP_MS = 10_000;
export async function handleBillingReconcile(
  req: Request,
  deps: BillingDeps,
  limits = RECONCILE_LIMITS,
): Promise<Response> {
  try {
    if (req.method !== "POST") {
      throw new BillingError(405, "method_not_allowed");
    }
    const supplied = req.headers.get("x-mr-server-key") ?? "";
    if (!deps.serviceKeys.length) throw unavailable();
    let authorized = false;
    for (const secret of deps.serviceKeys) {
      const matched = await sameSecret(supplied, secret, secret);
      authorized = matched || authorized;
    }
    if (!authorized) throw new BillingError(401, "unauthorized");
    if (deps.mode === "invalid" || !providerConfigured(deps.provider)) {
      return ok({ configured: false }, req, 200, headers);
    }
    const work = () => reconcileDue(deps, limits);
    return answerFirst(req, deps.background, "billing-reconcile", work) ??
      ok(await work(), req, 200, headers);
  } catch (e) {
    return responseErr(req, e);
  }
}
/** Aggregate counts only, no user IDs, billing payload or keys. */
async function reconcileDue(deps: BillingDeps, limits: typeof RECONCILE_LIMITS) {
  const started = Date.now();
  const d = withDeadline(deps, started + limits.workMs);
  // Several bounded batches per run: a burst of renewals must not wait for
  // the next cron minutes. Each user is attempted once per run.
  const seen = new Set<string>();
  let checked = 0, failed = 0;
  do {
    const users = await rpc(
      d.db,
      d.mode === "staging" ? "billing_due_staging_users" : "billing_due_users",
      { p_limit: 12 },
    );
    if (!Array.isArray(users) || users.some((x) => !isUuid(x))) {
      throw unavailable();
    }
    const fresh = (users as string[]).filter((u) => !seen.has(u));
    if (fresh.length === 0) break;
    fresh.forEach((u) => seen.add(u));
    const targets = d.mode === "staging" ? await stagingUsers(d, fresh) : fresh;
    const outcomes = await Promise.allSettled(
      targets.map((u) => reconcile(u, d)),
    );
    checked += targets.length;
    failed += outcomes.filter((x) => x.status === "rejected").length;
  } while (Date.now() - started < limits.admitMs);
  const health = obj(
    await rpc(
      withDeadline(deps, started + limits.answerMs).db,
      "billing_health",
    ),
  );
  const metrics: Record<string, number> = {};
  for (
    const name of [
      "pending_events",
      "older_than_10m",
      "late_active",
      "failing_jobs",
    ]
  ) {
    const val = health[name];
    if (typeof val !== "number" || !Number.isSafeInteger(val) || val < 0) {
      throw unavailable();
    }
    metrics[name] = val;
  }
  if (failed || metrics.older_than_10m || metrics.late_active) {
    console.warn(
      "[billing-reconcile] " + JSON.stringify({ failed, ...metrics }),
    );
  }
  return { configured: true, checked, failed, ...metrics };
}
