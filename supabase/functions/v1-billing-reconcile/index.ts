import { handle } from "../_shared/http.ts";
import { handleBillingReconcile } from "../_shared/billing/handlers.ts";
import { billingDeps } from "../_shared/billing/deps.ts";
Deno.serve(handle((req) => handleBillingReconcile(req, billingDeps())));
