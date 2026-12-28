// Orchestration only: provider reads + database-owned leases and transactions.
import { type SupabaseClient } from "npm:@supabase/supabase-js@2.121.0";
import { fail, ok, requireUser, type TokenVerifier } from "../http.ts";
import { checkAndIncrementIpRateLimit, getClientIp } from "../rate-limit.ts";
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
  lookup?: typeof fetchSubscription;
  limit?: (req: Request, userId?: string) => Promise<void>;
}
const unavailable = () => new BillingError(503, "billing_unavailable");
const obj = (x: unknown) => {
  if (typeof x !== "object" || !x || Array.isArray(x)) throw unavailable();
  return x as Record<string, unknown>;
};
async function rpc(db: Db, name: string, params?: Record<string, unknown>) {
  try {
    const { data, error } = await db.rpc(name, params);
    if (error) throw unavailable();
    return data;
  } catch {
    throw unavailable();
  }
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
      const r = await checkAndIncrementIpRateLimit(
        db,
        userId ? "user:" + userId : getClientIp(req),
        "v1-billing",
        userId ? 6 : 60,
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
export async function reconcile(
  userId: string,
  d: BillingDeps,
): Promise<"confirmed" | "busy" | "not_registered"> {
  if (!providerConfigured(d.provider)) throw unavailable();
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
    let snapshot = await load(userId, d.provider, "production");
    if (claim.sandbox_allowed && !active(snapshot)) {
      const test = await load(userId, d.provider, "sandbox");
      if (active(test)) snapshot = test;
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
    return "confirmed";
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
  const sales = s.sales_enabled && providerConfigured(d.provider) &&
    !!d.webhookAuth && !!d.webhookSigning;
  const canBuy = sales && s.registered && !s.is_pro;
  return {
    ...s,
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
    let result: "confirmed" | "busy" | "not_registered";
    try {
      result = await reconcile(user.id, d);
    } catch {
      // No provider configuration or outage: retain confirmed rights. Client polls instead of repeating a purchase.
      const status = await userStatus(user.id, d);
      return ok({ ...status, sync_status: "checking" }, req, 202, headers);
    }
    if (result === "not_registered") {
      throw new BillingError(403, "registration_required");
    }
    const status = await userStatus(user.id, d);
    const checked = result === "confirmed" && status.is_pro;
    return ok(
      { ...status, sync_status: checked ? "confirmed" : "checking" },
      req,
      checked ? 200 : 202,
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
  d: BillingDeps,
): Promise<Response> {
  try {
    const e = await authenticateWebhook(req, d.webhookAuth, d.webhookSigning);
    if (!providerConfigured(d.provider)) throw unavailable();
    const users = await rpc(d.db, "enqueue_billing_event", {
      p_event_id: e.id,
      p_event_type: e.type,
      p_environment: e.environment,
      p_event_at: e.eventAt,
      p_users: e.users,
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
      results.some((r) => r.status === "rejected" || r.value !== "confirmed")
    ) throw unavailable();
    return ok({ received: true }, req, 200, headers);
  } catch (e) {
    return responseErr(req, e);
  }
}
export async function handleBillingReconcile(
  req: Request,
  d: BillingDeps,
): Promise<Response> {
  try {
    if (req.method !== "POST") {
      throw new BillingError(405, "method_not_allowed");
    }
    const supplied = req.headers.get("x-mr-server-key") ?? "";
    if (!d.serviceKeys.length) throw unavailable();
    let authorized = false;
    for (const secret of d.serviceKeys) {
      const matched = await sameSecret(supplied, secret, secret);
      authorized = matched || authorized;
    }
    if (!authorized) throw new BillingError(401, "unauthorized");
    if (!providerConfigured(d.provider)) {
      return ok({ configured: false }, req, 200, headers);
    }
    const users = await rpc(d.db, "billing_due_users", { p_limit: 12 });
    if (!Array.isArray(users) || users.some((x) => !isUuid(x))) {
      throw unavailable();
    }
    const outcomes = await Promise.allSettled(
      users.map((u) => reconcile(u, d)),
    );
    const failed = outcomes.filter((x) => x.status === "rejected").length;
    // Aggregate counts only, no user IDs, billing payload or keys.
    const health = obj(await rpc(d.db, "billing_health"));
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
    return ok(
      { configured: true, checked: users.length, failed, ...metrics },
      req,
      200,
      headers,
    );
  } catch (e) {
    return responseErr(req, e);
  }
}
