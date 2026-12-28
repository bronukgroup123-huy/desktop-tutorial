import {
  serverServiceKeys,
  serviceClient,
  supabaseTokenVerifier,
} from "../http.ts";
import {
  type BillingDeps,
  billingMode,
  makeLimiter,
  providerFromEnv,
} from "./handlers.ts";
export function billingDeps(): BillingDeps {
  const serviceKeys = serverServiceKeys();
  const db = serviceClient(serviceKeys[0]);
  return {
    db,
    verify: supabaseTokenVerifier,
    provider: providerFromEnv((k) => Deno.env.get(k)),
    webhookAuth: Deno.env.get("REVENUECAT_WEBHOOK_AUTH") ?? "",
    webhookSigning: Deno.env.get("REVENUECAT_WEBHOOK_SIGNING_SECRET") ?? "",
    serviceKeys,
    mode: billingMode((k) => Deno.env.get(k)),
    limit: makeLimiter(db),
  };
}
