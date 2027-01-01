// ============================================================================
// v1-wave-alerts — щоденні сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19)
//
// POST v1-wave-alerts
//   → 200 { data: { users, areas, sent, skipped, remaining, failed, unconfirmed } } — GitHub Actions (OIDC), запасний запуск;
//   → 202 { data: { started: true } } — `x-mr-background: 1`, розклад бази щохвилини з 07:15 за Києвом (server key):
//     людей перевіряємо вже після відповіді, бо черга запитів бази чекає на неї, а через ту саму чергу працює Наглядач.
//
// Один виклик перевіряє стільки людей, скільки встигає менш ніж за хвилину; розклад викликає його, доки є кого перевіряти.
// Невдача — ще до двох спроб за день; хвилю позначено надісланою лише після прийнятого push.
//
// Для кожного користувача з пристроєм (сповіщення ввімкнено) і доступом (Pro або «Слідопит»):
// аналіз кожної ділянки на сьогодні (збережений або безкоштовне щоденне оновлення), і якщо в
// найкращого виду або альтернативи хвиля почалась (1–2-й день, рівень від середнього) —
// одне сповіщення на хвилю: «Зимовий опеньок: хвиля почалась. Найкращий день: пт». Назви ділянки в ньому немає:
// його видно на заблокованому екрані.
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import { HttpError, ok } from "../http.ts";
import { type AnalysisDeps, alertAnalysis, type AreaRow, kyivToday, loadUserAreas } from "./analysis.ts";

export interface WaveAlert {
  species: string;
  waveStart: string;
  title: string;
  body: string;
}

export interface WaveAlertDeps extends AnalysisDeps {
  /** Довірені server-side API keys — compatibility auth для внутрішніх викликів. */
  serviceKeys: readonly string[];
  /** Перевірка короткоживучого GitHub Actions OIDC token для планового workflow. */
  verifyScheduleToken?: (token: string) => Promise<boolean>;
  /** Надіслати push (`tag` — повтор замінює попереднє на екрані); `unregistered` — токен більше не дійсний, `disabled` — push вимкнено на сервері. */
  send: (token: string, msg: { title: string; body: string; data: Record<string, string>; tag: string }) => Promise<
    { ok: boolean; unregistered?: boolean; disabled?: boolean }
  >;
  /** Годинник тривалості виклику (тести). */
  clock?: () => number;
  /** Продовжити роботу після відповіді (EdgeRuntime.waitUntil); без нього робота — до відповіді. */
  background?: (work: Promise<void>) => void;
  /** Тестування: сповіщати всіх, не лише Pro / «Слідопит». */
  allowAll?: boolean;
}

const SERVER_KEY_HEADER = "x-mr-server-key";
const GITHUB_OIDC_HEADER = "x-mr-github-oidc";
const BACKGROUND_HEADER = "x-mr-background";

function shiftDays(date: string, n: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

/** Хвиля почалась (1–2-й день, рівень від середнього) у найкращого виду або альтернативи. */
export function waveStartAlert(data: Record<string, unknown>, today: string): WaveAlert | null {
  const days = (data.days as Array<Record<string, unknown>> | undefined) ?? [];
  const day = days.find((d) => d.date === today) ?? days[0];
  if (!day) return null;
  for (const key of ["top1", "alternative"]) {
    const s = day[key] as
      | { mushroom_type?: string; name_ua?: string; level?: string; wave?: { phase?: string; day?: number; days?: number } }
      | null
      | undefined;
    const w = s?.wave;
    if (!s?.mushroom_type || !w || w.phase !== "flush" || !w.day || w.day > 2) continue;
    if (!["medium", "high", "peak"].includes(String(s.level))) continue;
    const best = (data.best_day as { label?: string } | null | undefined)?.label;
    return {
      species: s.mushroom_type,
      waveStart: shiftDays(today, -(w.day - 1)),
      title: `${String(s.name_ua)}: хвиля почалась`,
      body: [`${w.day}-й день хвилі з ${w.days}.`, best ? `${best}.` : null, "Подивіться прогноз ділянки."]
        .filter(Boolean).join(" "),
    };
  }
  return null;
}

interface Leased {
  user_id: string;
  tokens: string[];
  attempt: number;
}
interface Counts {
  areas: number;
  sent: number;
  skipped: number;
}

/** Записує підсумок; збій — ще раз. Не записано — бронь спливе, і сповіщення з тією самою позначкою надішлють знову. */
async function endWave(deps: WaveAlertDeps, args: Record<string, unknown>): Promise<boolean> {
  for (let i = 0; i < 2; i++) {
    try {
      const { error } = await deps.db.rpc("wave_alert_end", args);
      if (!error) return true;
      logProviderFailure("warn", "[v1-wave-alerts] result not saved:", error);
    } catch (err) {
      logProviderFailure("warn", "[v1-wave-alerts] result not saved:", err);
    }
  }
  return false;
}

/** Ділянки однієї людини. failed — щось не вдалося; busy — хвилю зараз надсилає інший процес: перевірять ще раз. */
async function alertUser(deps: WaveAlertDeps, t: Leased, now: Date, today: string, n: Counts): Promise<"ok" | "failed" | "busy"> {
  let good = true, busy = false;
  for (const row of await loadUserAreas(deps.db, t.user_id) as AreaRow[]) {
    n.areas++;
    try {
      const res = await alertAnalysis(deps, t.user_id, row, now);
      if (!res || (!res.allowed && !deps.allowAll)) {
        n.skipped++;
        continue;
      }
      const alert = waveStartAlert(res.data, today);
      if (!alert) continue;
      const wave = { p_area_id: row.id, p_species: alert.species, p_wave_start: alert.waveStart };
      // Спершу бронюємо хвилю на дві хвилини: інший процес її не надішле, а якщо цей упаде — надішле наступний.
      const claim = await deps.db.rpc("wave_alert_begin", wave);
      if (claim.error) throw claim.error;
      const held = (Array.isArray(claim.data) ? claim.data[0] : claim.data) as
        | { lease: string | null; attempt: number; outcome: "held" | "accepted" | "busy" | "exhausted" }
        | null
        | undefined;
      if (!held?.lease) {
        if (held?.outcome === "busy") busy = true; // чи надішле той процес, ще невідомо — перевіримо пізніше
        // Повторювати більше не можна, але й «надіслано» це не означає: рахує wave_alert_remaining.
        else if (held?.outcome === "exhausted") console.warn("[v1-wave-alerts] send outcome unknown, giving up", { attempts: held.attempt });
        else if (held?.outcome !== "accepted") good = false;
        continue;
      }
      if (held.attempt > 1) console.warn("[v1-wave-alerts] previous send outcome unknown, retrying", { attempt: held.attempt });
      let delivered = false, retry = false;
      for (const token of t.tokens) {
        // Прогноз рахується секунди: за цей час сповіщення могли вимкнути або на телефоні ввійшов інший акаунт.
        const still = await deps.db.rpc("wave_alert_device_ok", { p_user_id: t.user_id, p_token: token });
        if (still.error) retry = true;
        if (still.data !== true) continue;
        const r = await deps.send(token, {
          title: alert.title,
          body: alert.body,
          data: { type: "wave_start", area_id: row.id, species: alert.species },
          tag: `wave:${row.id}:${alert.species}:${alert.waveStart}`,
        }).catch(() => ({ ok: false, unregistered: false, disabled: false }));
        if (r.ok) {
          delivered = true;
          n.sent++;
        } else if (r.unregistered) await deps.db.rpc("drop_push_device_of", { p_user_id: t.user_id, p_token: token });
        else if (!r.disabled) retry = true;
      }
      // Хоч один телефон сповіщено — повтор продублював би сповіщення на ньому. Нікого — бронь знімаємо.
      if (!await endWave(deps, { ...wave, p_lease: held.lease, p_accepted: delivered }) || (!delivered && retry)) good = false;
    } catch (err) {
      logProviderFailure("warn", "[v1-wave-alerts] area failed:", err);
      n.skipped++;
      good = false;
    }
  }
  return !good ? "failed" : busy ? "busy" : "ok";
}

/** Людей за один захід (паралельно) і час, після якого виклик не бере нових: решту візьме наступний. */
const LEASE_USERS = 5;
const TAKE_NEW_FOR_MS = 50_000;
/** У фоні — менше: сервер зупиняє процес за 150 с від старту, а той самий процес може прийняти й наступний виклик. */
const BACKGROUND_TAKE_NEW_FOR_MS = 30_000;

export async function handleWaveAlerts(req: Request, deps: WaveAlertDeps): Promise<Response> {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "Лише POST");
  const serverKey = req.headers.get(SERVER_KEY_HEADER) ?? "";
  let authorized = serverKey.length > 0 && deps.serviceKeys.includes(serverKey);
  const oidcToken = req.headers.get(GITHUB_OIDC_HEADER) ?? "";
  if (!authorized && oidcToken && deps.verifyScheduleToken) {
    try {
      authorized = await deps.verifyScheduleToken(oidcToken);
    } catch {
      authorized = false;
    }
  }
  if (!authorized) {
    throw new HttpError(401, "unauthorized", "Лише для розкладу");
  }
  const now = deps.now ? deps.now() : new Date();
  const today = kyivToday(now);
  if (deps.background && req.headers.get(BACKGROUND_HEADER) === "1") {
    deps.background(
      checkPeople(deps, now, today, BACKGROUND_TAKE_NEW_FOR_MS).then(
        (n) => console.info("[v1-wave-alerts] background", n),
        (err) => logProviderFailure("error", "[v1-wave-alerts] background failed:", err),
      ),
    );
    return ok({ started: true }, req, 202);
  }
  const n = await checkPeople(deps, now, today, TAKE_NEW_FOR_MS);

  const left = await deps.db.rpc("wave_alert_remaining", { p_day: today });
  const rest = left.data as { waiting?: unknown; failed?: unknown; unconfirmed?: unknown } | null;
  if (left.error || typeof rest?.waiting !== "number" || typeof rest.failed !== "number" || typeof rest.unconfirmed !== "number") {
    throw new HttpError(500, "db_error", "Не вдалося порахувати, скількох людей ще перевірити");
  }
  return ok({ ...n, remaining: rest.waiting, failed: rest.failed, unconfirmed: rest.unconfirmed }, req);
}

/** Бере людей групами, доки є кого й доки не минув `takeNewForMs`. */
async function checkPeople(deps: WaveAlertDeps, now: Date, today: string, takeNewForMs: number): Promise<Counts & { users: number }> {
  const clock = deps.clock ?? Date.now;
  const started = clock();

  const n: Counts = { areas: 0, sent: 0, skipped: 0 };
  let users = 0;
  do {
    const { data, error } = await deps.db.rpc("wave_alert_lease", { p_day: today, p_limit: LEASE_USERS });
    if (error) throw new HttpError(500, "db_error", "Не вдалося отримати пристрої");
    const leased = (Array.isArray(data) ? data : []) as Leased[];
    if (leased.length === 0) break;
    users += leased.length;
    await Promise.all(leased.map(async (t) => {
      let outcome: "ok" | "failed" | "busy" = "failed";
      try {
        outcome = await alertUser(deps, t, now, today, n);
      } catch (err) {
        logProviderFailure("warn", "[v1-wave-alerts] user failed:", err);
      }
      const who = { p_user_id: t.user_id, p_day: today, p_attempt: t.attempt };
      const done = outcome === "busy"
        ? await deps.db.rpc("wave_alert_defer", who)
        : await deps.db.rpc("wave_alert_finish", { ...who, p_ok: outcome === "ok" });
      if (done.error) console.warn("[v1-wave-alerts] finish failed"); // оренда мине — перевірять ще раз
    }));
  } while (clock() - started < takeNewForMs);
  return { users, ...n };
}
