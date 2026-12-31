// Provider errors can carry request headers, signed URLs, row values and stack
// traces. Log only a fixed operation name and bounded, allow-listed metadata.
// Keep the label supplied by repository code; never pass user/provider text.
const DIAGNOSTIC_CODES = new Set([
  "23502", "23503", "23505", "23514", "40001", "42501", "42601",
  "42P01", "57014", "PGRST116", "PGRST202",
]);

function ownValue(value: unknown, key: string): unknown {
  if (value === null || typeof value !== "object") return undefined;
  try {
    // Do not invoke getters or serialize arbitrary provider objects.
    return Object.getOwnPropertyDescriptor(value, key)?.value;
  } catch {
    return undefined;
  }
}

export function logProviderFailure(
  level: "warn" | "error",
  event: string,
  error: unknown,
): void {
  const status = ownValue(error, "status") ?? ownValue(error, "statusCode");
  const code = ownValue(error, "code");
  const metadata: { status?: number; code?: string } = {};
  if (typeof status === "number" && Number.isInteger(status) && status >= 100 && status <= 599) {
    metadata.status = status;
  }
  if (typeof code === "string" && DIAGNOSTIC_CODES.has(code)) metadata.code = code;
  console[level](event, metadata);
}
