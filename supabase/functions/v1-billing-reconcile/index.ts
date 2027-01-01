import { handle } from "../_shared/http.ts";
import { handleBillingReconcile } from "../_shared/billing/handlers.ts";
import { billingDeps } from "../_shared/billing/deps.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };

Deno.serve(handle((req) =>
  handleBillingReconcile(req, { ...billingDeps(), background: (work) => EdgeRuntime.waitUntil(work) })
));
