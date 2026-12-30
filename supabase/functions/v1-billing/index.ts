import { handle } from "../_shared/http.ts";
import { handleBilling } from "../_shared/billing/handlers.ts";
import { billingDeps } from "../_shared/billing/deps.ts";
Deno.serve(handle((req) => handleBilling(req, billingDeps())));
