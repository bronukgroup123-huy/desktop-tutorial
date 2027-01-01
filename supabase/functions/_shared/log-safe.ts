// Provider errors may contain request headers, signed URLs, row values and
// stack traces. Emit only fixed operation names and bounded diagnostic fields.
const NATIVE_ERROR_TYPES = new Map<object, string>([
  [Error.prototype, "Error"],
  [TypeError.prototype, "TypeError"],
  [RangeError.prototype, "RangeError"],
  [ReferenceError.prototype, "ReferenceError"],
  [SyntaxError.prototype, "SyntaxError"],
  [EvalError.prototype, "EvalError"],
  [URIError.prototype, "URIError"],
  [AggregateError.prototype, "AggregateError"],
  [DOMException.prototype, "DOMException"],
  [WebAssembly.CompileError.prototype, "WebAssembly.CompileError"],
  [WebAssembly.LinkError.prototype, "WebAssembly.LinkError"],
  [WebAssembly.RuntimeError.prototype, "WebAssembly.RuntimeError"],
]);

// A stack is not trusted text. A relative path is emitted only if it matches
// an actual repository module below our own file URL root. The inventory test
// keeps this allowlist current without requiring filesystem access in Edge.
const SOURCE_ROOT = new URL("../", import.meta.url);
const SOURCE_FILES = new Set([
  "_shared/billing/deps.ts",
  "_shared/billing/handlers.ts",
  "_shared/billing/revenuecat.ts",
  "_shared/cors.ts",
  "_shared/ewkb.ts",
  "_shared/forecast/alternative.ts",
  "_shared/forecast/calibration.ts",
  "_shared/forecast/constants.ts",
  "_shared/forecast/context.ts",
  "_shared/forecast/crowd.ts",
  "_shared/forecast/db.ts",
  "_shared/forecast/engine.ts",
  "_shared/forecast/fallback.ts",
  "_shared/forecast/flags.ts",
  "_shared/forecast/fruiting.ts",
  "_shared/forecast/matchers.ts",
  "_shared/forecast/open-meteo.ts",
  "_shared/forecast/regions-endpoint.ts",
  "_shared/forecast/regions.ts",
  "_shared/forecast/rules.ts",
  "_shared/forecast/scorer.ts",
  "_shared/forecast/terrain.ts",
  "_shared/forecast/types.ts",
  "_shared/forecast/warnings.ts",
  "_shared/forecast/wave.ts",
  "_shared/forecast/weather-cache.ts",
  "_shared/forecast/weather-grid.ts",
  "_shared/forecast/weather.ts",
  "_shared/github-actions-oidc.ts",
  "_shared/guardian/notifications/firebase.ts",
  "_shared/guardian/notifications/types.ts",
  "_shared/guardian/types.ts",
  "_shared/http.ts",
  "_shared/log-safe.ts",
  "_shared/picks/exif.ts",
  "_shared/picks/forest-shift.ts",
  "_shared/picks/fuzz.ts",
  "_shared/picks/image.ts",
  "_shared/picks/presentation.ts",
  "_shared/picks/text.ts",
  "_shared/picks/thumbnail.ts",
  "_shared/rate-limit.ts",
  "_shared/v1/air-alerts.ts",
  "_shared/v1/analysis.ts",
  "_shared/v1/app-config.ts",
  "_shared/v1/avatars.ts",
  "_shared/v1/background.ts",
  "_shared/v1/forecast-labels.ts",
  "_shared/v1/forecast.ts",
  "_shared/v1/forest-styles.ts",
  "_shared/v1/forest-zones.ts",
  "_shared/v1/friends.ts",
  "_shared/v1/guardian-archive.ts",
  "_shared/v1/guardian-io.ts",
  "_shared/v1/guardian.ts",
  "_shared/v1/identify-data.ts",
  "_shared/v1/me.ts",
  "_shared/v1/photo-cleanup.ts",
  "_shared/v1/pick-shares.ts",
  "_shared/v1/picks-map.ts",
  "_shared/v1/picks.ts",
  "_shared/v1/point-forecast.ts",
  "_shared/v1/pro.ts",
  "_shared/v1/profile-rules.ts",
  "_shared/v1/quiz.ts",
  "_shared/v1/region-access.ts",
  "_shared/v1/regions.ts",
  "_shared/v1/safety-content.ts",
  "_shared/v1/shop.ts",
  "_shared/v1/spores.ts",
  "_shared/v1/trip-feedback.ts",
  "_shared/v1/trophy-catalog.ts",
  "_shared/v1/wave-alerts.ts",
  "_shared/v1/weather-hours.ts",
  "_shared/v1/weather-insight.ts",
  "regions/index.ts",
  "v1-air-alerts/index.ts",
  "v1-analysis/index.ts",
  "v1-app-config/index.ts",
  "v1-billing-reconcile/index.ts",
  "v1-billing/index.ts",
  "v1-forecast/index.ts",
  "v1-forest-zones/index.ts",
  "v1-friends/index.ts",
  "v1-guardian-tick/index.ts",
  "v1-guardian/index.ts",
  "v1-me/index.ts",
  "v1-photo-cleanup/index.ts",
  "v1-picks/index.ts",
  "v1-quiz/index.ts",
  "v1-regions/index.ts",
  "v1-revenuecat-webhook/index.ts",
  "v1-shop/index.ts",
  "v1-telegram-webhook/index.ts",
  "v1-wave-alerts/index.ts",
]);
// V8 exposes a native lazy stack accessor on Error instances. Never call
// a provider-defined accessor; compare to the engine's getter.
const NATIVE_STACK_GETTER = Object.getOwnPropertyDescriptor(new Error(), "stack")?.get;

function ownDescriptor(value: unknown, key: string): PropertyDescriptor | undefined {
  if (value === null || typeof value !== "object") return undefined;
  try {
    return Object.getOwnPropertyDescriptor(value, key);
  } catch {
    return undefined;
  }
}

function ownValue(value: unknown, key: string): unknown {
  return ownDescriptor(value, key)?.value;
}

function diagnosticCode(code: unknown): code is string {
  if (typeof code !== "string") return false;
  // Reserve the PostgREST prefix for decimal codes. Bound the field; real
  // PostgREST codes are much shorter. All other SQLSTATE-shaped codes are valid.
  if (code.startsWith("PGRST")) {
    return code.length > 5 && code.length <= 17 && !/[^0-9]/.test(code.slice(5));
  }
  return code.length === 5 && !/[^A-Z0-9]/.test(code);
}

function nativeErrorType(error: unknown): string | undefined {
  if (error === null || typeof error !== "object") return undefined;
  try {
    // Never read error.name, error.constructor or user-controlled properties.
    return NATIVE_ERROR_TYPES.get(Object.getPrototypeOf(error));
  } catch {
    return undefined;
  }
}

function nativeErrorStack(error: unknown): string | undefined {
  const d = ownDescriptor(error, "stack");
  if (!d) return undefined;
  if (typeof d.value === "string") return d.value;
  if (!NATIVE_STACK_GETTER || d.get !== NATIVE_STACK_GETTER) return undefined;
  // Native formatting reads name/message. Reject custom accessors or non-text
  // fields rather than invoking any provider-supplied conversion.
  for (const key of ["name", "message"]) {
    const field = ownDescriptor(error, key);
    if (field && (field.get || field.set || typeof field.value !== "string")) return undefined;
  }
  try {
    const stack = Reflect.apply(NATIVE_STACK_GETTER, error, []);
    return typeof stack === "string" ? stack : undefined;
  } catch {
    return undefined;
  }
}

function sourceLocation(error: unknown): { file: string; line: number } | undefined {
  if (SOURCE_ROOT.protocol !== "file:") return undefined;
  const stack = nativeErrorStack(error);
  if (stack === undefined) return undefined;
  const root = SOURCE_ROOT.href;
  // The heading may itself contain multiple lines of user/provider text.
  // Skip all of them, not just the first line, so a diagnostic message
  // cannot masquerade as a stack frame. Use data descriptors only.
  let headingLines = 1;
  for (const key of ["name", "message"]) {
    const value = ownValue(error, key);
    if (typeof value !== "string") continue;
    if (value.length > 32_768) return undefined;
    headingLines += value.split("\n").length - 1;
  }
  // Process a bounded number of bytes/frames and never emit the full stack.
  for (const frame of stack.slice(0, 32_768).split("\n").slice(headingLines, headingLines + 64)) {
    if (!/^\s+at\s+/.test(frame)) continue;
    const start = frame.lastIndexOf(root);
    if (start < 0 || !/[ (]$/.test(frame.slice(0, start))) continue;
    const match = /^([a-zA-Z0-9_/-]+\.ts):([1-9][0-9]{0,5}):[1-9][0-9]{0,5}\)?$/.exec(
      frame.slice(start + root.length),
    );
    if (match && SOURCE_FILES.has(match[1])) return { file: match[1], line: Number(match[2]) };
  }
  return undefined;
}

export function logProviderFailure(
  level: "warn" | "error",
  event: string,
  error: unknown,
  includeSourceLocation = false,
): void {
  const status = ownValue(error, "status") ?? ownValue(error, "statusCode");
  const code = ownValue(error, "code");
  const type = nativeErrorType(error);
  const metadata: { status?: number; code?: string; type?: string; file?: string; line?: number } = {};
  if (typeof status === "number" && Number.isInteger(status) && status >= 100 && status <= 599) {
    metadata.status = status;
  }
  if (diagnosticCode(code)) metadata.code = code;
  if (type) {
    metadata.type = type;
    if (includeSourceLocation) Object.assign(metadata, sourceLocation(error));
  }
  console[level](event, metadata);
}
