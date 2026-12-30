import { handle } from "../_shared/http.ts";
import { handleRevenueCat } from "../_shared/billing/handlers.ts";
import { billingDeps } from "../_shared/billing/deps.ts";
Deno.serve(handle((req) => handleRevenueCat(req, billingDeps())));
