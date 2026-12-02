// ============================================================================
// Edge Function: v1-shop — «Магазин»: що купується за «спори» (ADR-021 §21.6.1; BACKEND_PLAN B9.6b)
// GET / POST /functions/v1/v1-shop — логіка в `_shared/v1/shop.ts`.
// ============================================================================

import { handle, serviceClient, supabaseTokenVerifier } from "../_shared/http.ts";
import { handleShop } from "../_shared/v1/shop.ts";

Deno.serve(handle((req) => handleShop(req, { db: serviceClient(), verify: supabaseTokenVerifier })));
