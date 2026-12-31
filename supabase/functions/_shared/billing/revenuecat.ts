// RevenueCat REST v2 + webhook security. No provider payloads or secrets in errors/logs.
// Docs: https://www.revenuecat.com/docs/integrations/webhooks
// https://www.revenuecat.com/docs/api-v2/customer/resources
// https://www.revenuecat.com/docs/api-v2/subscription-data-model
import { logProviderFailure } from "../log-safe.ts";

export class BillingError extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
  }
}
const unavailable = () => new BillingError(503, "billing_unavailable");
const badPayload = () => new BillingError(400, "invalid_billing_event");
const encoder = new TextEncoder();
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v: unknown): v is string =>
  typeof v === "string" && UUID.test(v);
const record = (v: unknown): Record<string, unknown> => {
  if (v === null || typeof v !== "object" || Array.isArray(v)) {
    throw unavailable();
  }
  return v as Record<string, unknown>;
};
async function key(s: string) {
  return await crypto.subtle.importKey(
    "raw",
    encoder.encode(s),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
}
export async function sameSecret(
  actual: string,
  expected: string,
  signingKey: string,
): Promise<boolean> {
  if (actual.length > 4096 || !actual) return false;
  const k = await key(signingKey);
  const signature = await crypto.subtle.sign(
    "HMAC",
    k,
    encoder.encode(expected),
  );
  return await crypto.subtle.verify(
    "HMAC",
    k,
    signature,
    encoder.encode(actual),
  );
}
async function boundedBytes(
  body: ReadableStream<Uint8Array> | null,
  max: number,
  onError: () => BillingError,
) {
  if (!body) return new Uint8Array();
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let n = 0;
  try {
    while (true) {
      const r = await reader.read();
      if (r.done) break;
      n += r.value.byteLength;
      if (n > max) {
        await reader.cancel();
        throw onError();
      }
      chunks.push(r.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(n);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return bytes;
}
export interface BillingEvent {
  id: string;
  type: string;
  environment: "production" | "sandbox" | "unknown";
  eventAt: string | null;
  users: string[];
}
export async function authenticateWebhook(
  req: Request,
  auth: string,
  signing: string,
  nowMs = Date.now(),
): Promise<BillingEvent> {
  if (!auth || !signing) throw unavailable();
  if (req.method !== "POST") throw new BillingError(405, "method_not_allowed");
  if (
    !await sameSecret(req.headers.get("authorization") ?? "", auth, signing)
  ) throw new BillingError(401, "invalid_webhook_auth");
  if (
    req.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !==
      "application/json"
  ) throw new BillingError(415, "unsupported_media_type");
  const max = 128 * 1024;
  const contentLength = req.headers.get("content-length");
  if (
    contentLength !== null &&
    (!/^\d+$/.test(contentLength) || Number(contentLength) > max)
  ) throw new BillingError(413, "body_too_large");
  const header = req.headers.get("x-revenuecat-webhook-signature") ?? "";
  const match = /^t=(\d{1,12}),\s*v1=([0-9a-f]{64})$/i.exec(header);
  if (!match || Math.abs(nowMs / 1000 - Number(match[1])) > 300) {
    throw new BillingError(401, "invalid_webhook_signature");
  }
  let body: Uint8Array;
  try {
    body = await boundedBytes(
      req.body,
      max,
      () => new BillingError(413, "body_too_large"),
    );
  } catch (e) {
    if (e instanceof BillingError) throw e;
    throw badPayload();
  }
  const prefix = encoder.encode(match[1] + ".");
  const message = new Uint8Array(prefix.length + body.length);
  message.set(prefix);
  message.set(body, prefix.length);
  const signature = Uint8Array.from(
    match[2].match(/../g)!,
    (h) => parseInt(h, 16),
  );
  if (
    !await crypto.subtle.verify("HMAC", await key(signing), signature, message)
  ) throw new BillingError(401, "invalid_webhook_signature");
  try {
    const payload = record(
      JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(body)),
    );
    const event = record(payload.event);
    // Only metadata and UUIDs are carried beyond this trust boundary.
    if (
      typeof event.id !== "string" ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(event.id) ||
      typeof event.type !== "string" ||
      !/^[A-Z][A-Z0-9_]{0,63}$/.test(event.type)
    ) throw badPayload();
    const ids: unknown[] = [event.app_user_id, event.original_app_user_id];
    for (
      const list of [
        event.aliases,
        event.transferred_from,
        event.transferred_to,
      ]
    ) {
      if (list === undefined || list === null) continue;
      if (!Array.isArray(list) || list.length > 50) throw badPayload();
      ids.push(...list);
    }
    const users = [...new Set(ids.filter(isUuid).map((id) => id.toLowerCase()))]
      .sort();
    if (users.length > 50) throw badPayload();
    const environment = event.environment === "PRODUCTION"
      ? "production"
      : event.environment === "SANDBOX"
      ? "sandbox"
      : "unknown";
    const ts = event.event_timestamp_ms;
    const eventAt =
      typeof ts === "number" && Number.isSafeInteger(ts) && ts > 0 &&
        ts < 8.64e15
        ? new Date(ts).toISOString()
        : null;
    return { id: event.id, type: event.type, environment, eventAt, users };
  } catch {
    throw badPayload();
  }
}

export type SubscriptionState =
  | "active"
  | "grace_period"
  | "pending"
  | "expired"
  | "account_hold"
  | "paused"
  | "revoked";
export interface Snapshot {
  state: SubscriptionState;
  validUntil: string | null;
  willRenew: boolean;
  productId: string | null;
  environment: "production" | "sandbox";
}
export interface ProviderConfig {
  apiKey: string;
  projectId: string;
  entitlementId: string;
  productIds: readonly string[];
}
export const providerConfigured = (c: ProviderConfig) =>
  !!(c.apiKey && c.projectId && c.entitlementId && c.productIds.length === 2 &&
    new Set(c.productIds).size === 2);
function list(v: unknown) {
  const o = record(v);
  if (
    o.object !== "list" || !Array.isArray(o.items) || o.items.length > 100 ||
    (o.next_page !== null && typeof o.next_page !== "string")
  ) throw unavailable();
  return { items: o.items, next: o.next_page as string | null };
}
function expiry(v: unknown): number | null {
  if (v === null) return null;
  if (
    typeof v !== "number" || !Number.isSafeInteger(v) || v <= 0 || v >= 8.64e15
  ) throw unavailable();
  return v;
}
const empty = (environment: Snapshot["environment"]): Snapshot => ({
  state: "expired",
  validUntil: null,
  willRenew: false,
  productId: null,
  environment,
});
// Explicitly filter on original and current ownership; aliases/TRANSFER never transfer a paid grant to foreign UUID.
export function selectSubscription(
  rows: unknown[],
  userId: string,
  config: ProviderConfig,
  environment: Snapshot["environment"],
  nowMs: number,
): Snapshot {
  const candidates: Snapshot[] = [];
  for (const raw of rows) {
    const s = record(raw);
    if (
      s.object !== "subscription" || typeof s.customer_id !== "string" ||
      typeof s.original_customer_id !== "string" ||
      typeof s.environment !== "string" || typeof s.store !== "string" ||
      typeof s.ownership !== "string"
    ) throw unavailable();
    if (
      s.customer_id !== userId || s.original_customer_id !== userId ||
      s.environment !== environment || s.store !== "play_store" ||
      s.ownership !== "purchased"
    ) continue;
    if (
      typeof s.product_id !== "string" ||
      !config.productIds.includes(s.product_id)
    ) continue;
    const ent = list(s.entitlements);
    if (ent.next !== null) throw unavailable(); // an incomplete association is not proof
    const hasEntitlement = ent.items.some((raw) => {
      const e = record(raw);
      return e.id === config.entitlementId &&
        e.project_id === config.projectId && e.state === "active";
    });
    // A pending purchase may not yet be associated with an active entitlement.
    // The provider also drops the entitlement while a subscription is paused or its
    // payment is being retried. Either is a reason to wait, never a source of Pro rights.
    if (
      !hasEntitlement && s.pending_payment !== true &&
      !["incomplete", "paused", "in_billing_retry"].includes(String(s.status))
    ) continue;
    if (
      typeof s.gives_access !== "boolean" ||
      typeof s.pending_payment !== "boolean" || typeof s.status !== "string" ||
      typeof s.auto_renewal_status !== "string"
    ) throw unavailable();
    const end = expiry(s.ends_at);
    let state: SubscriptionState = "expired";
    if (
      hasEntitlement && s.gives_access &&
      (s.status === "active" || s.status === "trialing" ||
        s.status === "in_grace_period")
    ) {
      // Confirmed end is required; never invent a grace duration.
      if (end === null || end <= nowMs) throw unavailable();
      state = s.status === "in_grace_period" ? "grace_period" : "active";
      // Existing paid access is explicit in gives_access and the current end.
      // A pending next payment must not erase that affirmative provider state.
    } else if (s.status === "paused") state = "paused";
    else if (s.status === "in_billing_retry") state = "account_hold";
    else if (s.status === "incomplete" || s.pending_payment) state = "pending";
    else if (
      s.status !== "expired" && s.status !== "active" &&
      s.status !== "trialing" && s.status !== "in_grace_period"
    ) throw unavailable();
    else if (s.status !== "expired") state = "revoked";
    candidates.push({
      state,
      validUntil: end === null ? null : new Date(end).toISOString(),
      willRenew: ["will_renew", "will_change_product", "has_already_renewed"]
        .includes(s.auto_renewal_status),
      productId: s.product_id,
      environment,
    });
  }
  // Current rights first; then states the person can still resolve. An older
  // finished subscription must not hide a purchase on hold or paused.
  const RANK: Partial<Record<SubscriptionState, number>> = {
    active: 4,
    grace_period: 4,
    pending: 3,
    account_hold: 2,
    paused: 1,
  };
  candidates.sort((a, b) =>
    (RANK[b.state] ?? 0) - (RANK[a.state] ?? 0) ||
    (Date.parse(b.validUntil ?? "") || 0) -
      (Date.parse(a.validUntil ?? "") || 0)
  );
  return candidates[0] ?? empty(environment);
}
/** Whole lookup, all pages and bodies: one slow customer must not outlive the caller. */
const LOOKUP_BUDGET_MS = 8000;
export async function fetchSubscription(
  userId: string,
  config: ProviderConfig,
  environment: Snapshot["environment"],
  fetcher: typeof fetch = fetch,
  nowMs = Date.now(),
  budgetMs = LOOKUP_BUDGET_MS,
): Promise<Snapshot> {
  if (!isUuid(userId) || !providerConfigured(config)) throw unavailable();
  const path = "/v2/projects/" + encodeURIComponent(config.projectId) +
    "/customers/" + encodeURIComponent(userId) + "/subscriptions";
  const origin = "https://api.revenuecat.com";
  let url = new URL(path, origin);
  url.searchParams.set("environment", environment);
  url.searchParams.set("limit", "100");
  const rows: unknown[] = [];
  const seen = new Set<string>();
  const budget = AbortSignal.timeout(budgetMs);
  try {
    for (let page = 0; page < 5; page++) {
      budget.throwIfAborted();
      if (seen.has(url.href)) throw unavailable();
      seen.add(url.href);
      const resp = await fetcher(url, {
        headers: {
          Authorization: "Bearer " + config.apiKey,
          Accept: "application/json",
        },
        redirect: "error",
        signal: AbortSignal.any([budget, AbortSignal.timeout(5000)]),
      });
      // A missing customer is not proof of revoked access (e.g. configuration error).
      if (!resp.ok) throw { status: resp.status };
      const decoded = JSON.parse(
        new TextDecoder("utf-8", { fatal: true }).decode(
          await boundedBytes(resp.body, 1024 * 1024, unavailable),
        ),
      );
      const l = list(decoded);
      rows.push(...l.items);
      if (l.next === null) {
        return selectSubscription(rows, userId, config, environment, nowMs);
      }
      const next = new URL(l.next, origin);
      if (
        next.origin !== origin || next.pathname !== path || next.username ||
        next.password || next.hash ||
        next.searchParams.getAll("environment").some((x) => x !== environment)
      ) throw unavailable();
      next.searchParams.set("environment", environment);
      url = next;
    }
  } catch (e) {
    // Fixed event name plus HTTP status/error type only: no customer id, body or key.
    if (e instanceof BillingError) {
      logProviderFailure("error", "[billing] provider answer rejected", undefined);
    } else logProviderFailure("error", "[billing] provider read failed", e);
    throw unavailable();
  }
  logProviderFailure("error", "[billing] provider answer has too many pages", undefined);
  throw unavailable();
}
