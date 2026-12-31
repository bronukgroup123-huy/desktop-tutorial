// ============================================================================
// v1-wave-alerts — щоденні сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19)
//
// POST v1-wave-alerts (GitHub Actions OIDC або сумісний server key; ~07:15 Київ)
//   → 200 { data: { users, areas, sent, skipped, remaining, failed } }
//
// Один виклик перевіряє стільки людей, скільки встигає за ~хвилину; розклад викликає його, доки remaining > 0.
// Невдача — ще до двох спроб за день; хвилю позначено надісланою лише після прийнятого push.
//
// Для кожного користувача з пристроєм (сповіщення ввімкнено) і доступом (Pro або «Слідопит»):
// аналіз кожної ділянки на сьогодні (збережений або безкоштовне щоденне оновлення), і якщо в
// найкращого виду або альтернативи хвиля почалась (1–2-й день, рівень від середнього) —
// одне сповіщення на хвилю: «Броники: зимовий опеньок — хвиля почалась. Найкращий день: пт».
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
  /** Надіслати push; `unregistered` — токен більше не дійсний, `disabled` — push вимкнено на сервері. */
  send: (token: string, msg: { title: string; body: string; data: Record<string, string> }) => Promise<
    { ok: boolean; unregistered?: boolean; disabled?: boolean }
  >;
  /** Годинник тривалості виклику (тести). */
  clock?: () => number;
  /** Тестування: сповіщати всіх, не лише Pro / «Слідопит». */
  allowAll?: boolean;
}

const SERVER_KEY_HEADER = "x-mr-server-key";
const GITHUB_OIDC_HEADER = "x-mr-github-oidc";

function shiftDays(date: string, n: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

/** Хвиля почалась (1–2-й день, рівень від середнього) у найкращого виду або альтернативи. */
export function waveStartAlert(data: Record<string, unknown>, areaTitle: string, today: string): WaveAlert | null {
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
      title: `${areaTitle}: ${String(s.name_ua).toLowerCase()} — хвиля почалась`,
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

/** Ділянки однієї людини. `false` — щось не вдалося: ту саму людину перевірять ще раз. */
async function alertUser(deps: WaveAlertDeps, t: Leased, now: Date, today: string, n: Counts): Promise<boolean> {
  let good = true;
  for (const row of await loadUserAreas(deps.db, t.user_id) as AreaRow[]) {
    n.areas++;
    try {
      const res = await alertAnalysis(deps, t.user_id, row, now);
      if (!res || (!res.allowed && !deps.allowAll)) {
        n.skipped++;
        continue;
      }
      const alert = waveStartAlert(res.data, (row.label && row.label.trim()) || `Ділянка ${row.slot}`, today);
      if (!alert) continue;
      const wave = { p_area_id: row.id, p_species: alert.species, p_wave_start: alert.waveStart };
      // Спершу бронюємо хвилю: інший процес чи збій запису після надсилання вже не дадуть дубля.
      const claim = await deps.db.rpc("claim_wave_alert", wave);
      if (claim.error) throw claim.error;
      if (claim.data !== true) continue;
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
        }).catch(() => ({ ok: false, unregistered: false, disabled: false }));
        if (r.ok) {
          delivered = true;
          n.sent++;
        } else if (r.unregistered) await deps.db.rpc("drop_push_device_of", { p_user_id: t.user_id, p_token: token });
        else if (!r.disabled) retry = true;
      }
      // Хоч один телефон сповіщено — повтор продублював би сповіщення на ньому. Нікого — бронь знімаємо.
      if (!delivered) {
        const free = await deps.db.rpc("release_wave_alert", wave);
        if (free.error) logProviderFailure("warn", "[v1-wave-alerts] release failed:", free.error);
        if (retry) good = false;
      }
    } catch (err) {
      logProviderFailure("warn", "[v1-wave-alerts] area failed:", err);
      n.skipped++;
      good = false;
    }
  }
  return good;
}

/** Людей за один захід (паралельно) і час, після якого виклик не бере нових: решту візьме наступний. */
const LEASE_USERS = 5;
const TAKE_NEW_FOR_MS = 50_000;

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
      let good = false;
      try {
        good = await alertUser(deps, t, now, today, n);
      } catch (err) {
        logProviderFailure("warn", "[v1-wave-alerts] user failed:", err);
      }
      const done = await deps.db.rpc("wave_alert_finish", {
        p_user_id: t.user_id,
        p_day: today,
        p_attempt: t.attempt,
        p_ok: good,
      });
      if (done.error) console.warn("[v1-wave-alerts] finish failed"); // оренда мине — перевірять ще раз
    }));
  } while (clock() - started < TAKE_NEW_FOR_MS);

  const left = await deps.db.rpc("wave_alert_remaining", { p_day: today });
  const rest = left.data as { waiting?: unknown; failed?: unknown } | null;
  if (left.error || typeof rest?.waiting !== "number" || typeof rest.failed !== "number") {
    throw new HttpError(500, "db_error", "Не вдалося порахувати, скількох людей ще перевірити");
  }
  return ok({ users, ...n, remaining: rest.waiting, failed: rest.failed }, req);
}
