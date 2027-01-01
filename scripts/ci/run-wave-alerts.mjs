import { appendFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const OIDC_TIMEOUT_MS = 60_000;
const WAVE_ALERT_TIMEOUT_MS = 280_000;
// Один виклик перевіряє частину людей; повторюємо, доки лишаються.
const RUN_LIMIT_MS = 45 * 60_000;
const PAUSE_MS = 60_000;
const MAX_FAILURES_IN_ROW = 3;
// Ранкову розсилку веде розклад бази (wave_alert_tick, до 10:00 за Києвом); цей запуск — запасний.
const MORNING_ENDS_AT_HOUR = 10;
const kyivHour = (ms) => Number(new Intl.DateTimeFormat("en-GB", { timeZone: "Europe/Kyiv", hour: "2-digit", hourCycle: "h23" }).format(ms));
const FIELDS = ["users", "areas", "sent", "skipped", "remaining", "failed"];
const SAFE_ERROR_CODE = /^[a-z][a-z0-9_]{0,63}$/;
const SAFE_PROJECT_REF = /^[a-z0-9]{10,40}$/;
const SAFE_OIDC_TOKEN = /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
const OIDC_HEADER = "x-mr-github-oidc";

function required(env, name) {
  const value = env[name]?.trim();
  if (!value) throw new Error(`${name} is required`);
  return value;
}

async function request(fetchImpl, stage, url, init, timeoutMs) {
  try {
    return await fetchImpl(url, { ...init, signal: AbortSignal.timeout(timeoutMs) });
  } catch (error) {
    const kind = error instanceof Error ? error.name : "unknown_error";
    throw new Error(`${stage} request failed (${kind})`);
  }
}

async function readJson(response, stage) {
  try {
    return await response.json();
  } catch {
    throw new Error(`${stage} returned invalid JSON`);
  }
}

function safeRemoteError(payload) {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const code = payload.error;
  return typeof code === "string" && SAFE_ERROR_CODE.test(code) ? code : null;
}

function validateResult(payload) {
  const data = payload?.data;
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new Error("v1-wave-alerts returned an invalid success payload");
  }
  for (const field of FIELDS) {
    if (!Number.isSafeInteger(data[field]) || data[field] < 0) {
      throw new Error(`v1-wave-alerts returned an invalid data.${field}`);
    }
  }
  // Попередня версія сервера цього поля не має.
  const unconfirmed = data.unconfirmed ?? 0;
  if (!Number.isSafeInteger(unconfirmed) || unconfirmed < 0) throw new Error("v1-wave-alerts returned an invalid data.unconfirmed");
  return { ...data, unconfirmed };
}

async function githubOidcToken(fetchImpl, env, audience) {
  const requestUrl = new URL(required(env, "ACTIONS_ID_TOKEN_REQUEST_URL"));
  const oidcHost = requestUrl.hostname.toLowerCase();
  if (
    requestUrl.protocol !== "https:" ||
    (oidcHost !== "token.actions.githubusercontent.com" && !oidcHost.endsWith(".actions.githubusercontent.com"))
  ) {
    throw new Error("ACTIONS_ID_TOKEN_REQUEST_URL is not a trusted GitHub endpoint");
  }
  const requestToken = required(env, "ACTIONS_ID_TOKEN_REQUEST_TOKEN");
  requestUrl.searchParams.set("audience", audience);

  const response = await request(
    fetchImpl,
    "GitHub OIDC",
    requestUrl,
    { headers: { Authorization: `bearer ${requestToken}`, Accept: "application/json" } },
    OIDC_TIMEOUT_MS,
  );
  if (!response.ok) throw new Error(`GitHub OIDC returned HTTP ${response.status}`);
  const payload = await readJson(response, "GitHub OIDC");
  const token = payload?.value;
  if (typeof token !== "string" || token.length > 20_000 || !SAFE_OIDC_TOKEN.test(token)) {
    throw new Error("GitHub OIDC returned an invalid token");
  }
  return token;
}

export async function runWaveAlerts({
  env = process.env,
  fetchImpl = globalThis.fetch,
  write = (line) => process.stdout.write(`${line}\n`),
  appendSummary = (path, content) => appendFileSync(path, content, "utf8"),
  now = Date.now,
  pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
} = {}) {
  const projectId = required(env, "SUPABASE_PROJECT_ID");
  if (!SAFE_PROJECT_REF.test(projectId)) throw new Error("SUPABASE_PROJECT_ID has an invalid format");

  const functionUrl = `https://${projectId}.supabase.co/functions/v1/v1-wave-alerts`;
  const started = now();
  const total = { users: 0, areas: 0, sent: 0, skipped: 0, remaining: 0, failed: 0, unconfirmed: 0 };
  let failures = 0;
  for (;;) {
    let data;
    try {
      data = await callOnce({ env, fetchImpl, write, functionUrl });
      failures = 0;
    } catch (error) {
      // Збій сервера чи мережі не скасовує решту людей; відмова в доступі — одразу помилка.
      if (!error.retryable || ++failures >= MAX_FAILURES_IN_ROW || now() - started > RUN_LIMIT_MS) throw error;
      write(`${error.message}; retrying`);
      await pause(PAUSE_MS);
      continue;
    }
    for (const field of ["users", "areas", "sent", "skipped"]) total[field] += data[field];
    total.remaining = data.remaining;
    total.failed = data.failed;
    total.unconfirmed = data.unconfirmed;
    if (data.remaining === 0) break;
    if (now() - started > RUN_LIMIT_MS) break;
    if (data.users === 0) await pause(PAUSE_MS); // решта чекає на повторну спробу
  }

  const compact = JSON.stringify(total);
  write(`Wave alerts completed: ${compact}`);
  if (env.GITHUB_STEP_SUMMARY) appendSummary(env.GITHUB_STEP_SUMMARY, `### Сповіщення про хвилі: ${compact}\n`);
  // Кілька людей могли ввімкнути сповіщення вже вдень; якщо ж так щодня — ранковий розклад не працює.
  if (total.users > 0 && kyivHour(started) >= MORNING_ENDS_AT_HOUR) {
    write(`::warning::Wave alerts: ${total.users} users were not checked by the morning database schedule`);
  }
  if (total.failed > 0) write(`::warning::Wave alerts: ${total.failed} users could not be checked today`);
  if (total.unconfirmed > 0) write(`::warning::Wave alerts: delivery of ${total.unconfirmed} alerts is unconfirmed`);
  if (total.remaining > 0) throw new Error(`Wave alerts ran out of time, ${total.remaining} users left`);
  return total;
}

async function callOnce({ env, fetchImpl, write, functionUrl }) {
  // Токен GitHub живе кілька хвилин, тому на кожен виклик — новий.
  const oidcToken = await githubOidcToken(fetchImpl, env, functionUrl);
  write(`::add-mask::${oidcToken}`);

  let alertResponse;
  try {
    alertResponse = await request(
      fetchImpl,
      "v1-wave-alerts",
      functionUrl,
      {
        method: "POST",
        headers: {
          [OIDC_HEADER]: oidcToken,
          "Content-Type": "application/json",
        },
        body: "{}",
      },
      WAVE_ALERT_TIMEOUT_MS,
    );
  } catch (error) {
    throw retryable(error);
  }
  let payload = null;
  try {
    payload = await alertResponse.json();
  } catch {
    if (alertResponse.ok) throw new Error("v1-wave-alerts returned invalid JSON");
  }
  if (!alertResponse.ok) {
    const remoteCode = safeRemoteError(payload);
    const error = new Error(`v1-wave-alerts returned HTTP ${alertResponse.status}${remoteCode ? ` (${remoteCode})` : ""}`);
    throw alertResponse.status >= 500 ? retryable(error) : error;
  }
  return validateResult(payload);
}

const retryable = (error) => Object.assign(error, { retryable: true });

const isMain = process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  runWaveAlerts().catch((error) => {
    const message = error instanceof Error ? error.message : "unknown error";
    process.stderr.write(`::error::${message}\n`);
    process.exitCode = 1;
  });
}
