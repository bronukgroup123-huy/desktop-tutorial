import { requestedRegion } from "./region-access.ts";
// ============================================================================
// v1-picks: карта тук-туків і картка точки (BACKEND_PLAN B3.3; ADR-018 §18.2, §18.5)
//
// GET v1-picks/map?bbox=minLng,minLat,maxLng,maxLat&mine=true|false
//   → 200 { data: { points: [...], truncated } }
// GET v1-picks/{id}
//   → 200 { data: { ...картка } } · 404 pick_not_found
// GET v1-picks/species
//   → 200 { data: { species: [...], unknown_label } } — список для вибору назви
//
// Користувач бачить публічні точки інших у своїй області (сірі — «Перевіряється»,
// зелені — «Підтверджено») і власні точки; `mine=true` додає власні приватні.
//
// Приватність: для чужих точок із БД приходить лише зсунуте місце (display_geom,
// 300–500 м). Точні координати — тільки автору (`is_exact: true`). У картці чужої
// точки немає ні імені, ні id автора, ні точного часу зйомки — лише дата.
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import { type AuthUser, HttpError, ok } from "../http.ts";
import { pickPresentation, speciesLabel, UNKNOWN_SPECIES_LABEL } from "../picks/presentation.ts";
import type { PicksDeps } from "./picks.ts";
import { sharedFromLabel, sharedWithLabel } from "./pick-shares.ts";

/** Максимум точок в одній відповіді; якщо їх більше — `truncated: true`. */
export const MAP_LIMIT = 500;
/** Термін дії посилання на фото в картці, секунди. */
export const PHOTO_URL_TTL_S = 600;
/** Найбільший bbox (як у v1-forest-zones): найбільша область ≈ 4.5° × 3°. */
export const MAX_BBOX_LNG_SPAN = 8;
export const MAX_BBOX_LAT_SPAN = 6;
export const PHOTO_DISCLAIMER = "Фото користувача — не порада їсти гриб";

/** Причини скарги — лише про фото (назва виду й місце — не сюди). Ті самі id — у CHECK таблиці pick_photo_reports. */
export const PHOTO_REPORT_REASONS = [
  { id: "not_mushroom", label: "На фото не гриб" },
  { id: "not_own", label: "Чуже фото або знімок екрана" },
  { id: "person", label: "На фото людина або особисті дані" },
  { id: "offensive", label: "Образливе або непристойне" },
] as const;

const NUM = String.raw`-?\d+(?:\.\d+)?`;
const BBOX_RE = new RegExp(`^${NUM},${NUM},${NUM},${NUM}$`);

export interface PicksMapQuery {
  bbox: [number, number, number, number] | null;
  /** Показати й власні приватні точки (перемикач «Приватні точки»). */
  mine: boolean;
}

export function parsePicksMapQuery(url: URL): PicksMapQuery {
  const p = url.searchParams;

  let bbox: PicksMapQuery["bbox"] = null;
  const rawBbox = p.get("bbox");
  if (rawBbox !== null) {
    if (!BBOX_RE.test(rawBbox)) {
      throw new HttpError(400, "invalid_bbox", "bbox: minLng,minLat,maxLng,maxLat");
    }
    const [minLng, minLat, maxLng, maxLat] = rawBbox.split(",").map(Number);
    if (
      minLng >= maxLng || minLat >= maxLat ||
      minLng < -180 || maxLng > 180 || minLat < -90 || maxLat > 90
    ) {
      throw new HttpError(400, "invalid_bbox", "Некоректні межі bbox");
    }
    if (maxLng - minLng > MAX_BBOX_LNG_SPAN || maxLat - minLat > MAX_BBOX_LAT_SPAN) {
      throw new HttpError(400, "bbox_too_large", "Запитана ділянка більша за область");
    }
    bbox = [minLng, minLat, maxLng, maxLat];
  }

  const rawMine = p.get("mine");
  if (rawMine !== null && !["true", "false", "1", "0"].includes(rawMine)) {
    throw new HttpError(400, "invalid_mine", "mine: true або false");
  }
  return { bbox, mine: rawMine === "true" || rawMine === "1" };
}

interface MapRow {
  id: string;
  lat: number;
  lng: number;
  is_mine: boolean;
  pick_type: string;
  verification_status: string;
  species_id: string | null;
  name_ua: string | null;
  /** Нік автора, якщо цю приватну точку поширили мені (B9.4); інакше null. */
  shared_from?: string | null;
  /** Вибраний автором значок (B9.6) — БД дає лише для приватної точки, своєї або поширеної мені. */
  marker_item?: string | null;
}

const MARKER_ID_RE = /^marker_[a-z0-9_]{1,32}$/;

/** Точка карти: готові підпис і колір; `is_exact` — для власних і поширених мені (B9.4) точок. */
export function shapeMapPoint(row: MapRow): Record<string, unknown> {
  const mine = row.is_mine === true;
  const shared = !mine && row.shared_from !== undefined && row.shared_from !== null;
  return {
    id: row.id,
    lat: row.lat,
    lng: row.lng,
    is_exact: mine || shared,
    is_mine: mine,
    visibility: row.pick_type,
    species_id: row.species_id ?? null,
    name_label: speciesLabel(row.name_ua),
    ...pickPresentation(row.pick_type, row.verification_status),
    shared_from_label: shared ? sharedFromLabel(row.shared_from) : null,
  };
}

/** Значок автора (B9.6) — лише на приватній точці, своїй або поширеній мені; публічні й чужі — стандартні. */
export function mapMarkerItem(row: MapRow): string | null {
  const visible = row.is_mine === true || (row.shared_from !== undefined && row.shared_from !== null);
  return visible && row.pick_type === "private" && typeof row.marker_item === "string" &&
      MARKER_ID_RE.test(row.marker_item)
    ? row.marker_item
    : null;
}

function dbFail(what: string, error: unknown): never {
  logProviderFailure("error", `[v1-picks] ${what} failed:`, error);
  throw new HttpError(500, "db_error", "Помилка бази даних");
}

export async function handlePicksMap(
  req: Request,
  url: URL,
  user: AuthUser,
  deps: PicksDeps,
): Promise<Response> {
  const regionId = await requestedRegion(deps.db, user.id, new URL(req.url));
  const q = parsePicksMapQuery(url);

  const { data, error } = await deps.db.rpc("get_picks_map_guarded", {
    p_user_id: user.id,
    p_region_id: regionId,
    p_min_lng: q.bbox?.[0] ?? null,
    p_min_lat: q.bbox?.[1] ?? null,
    p_max_lng: q.bbox?.[2] ?? null,
    p_max_lat: q.bbox?.[3] ?? null,
    p_include_private: q.mine,
    p_limit: MAP_LIMIT,
  });
  if (error) { if ((error as {message?:string}).message==="outside_home_region") throw new HttpError(403,"outside_home_region","Область більше не доступна"); dbFail("get_picks_map_guarded",error); }

  const rows = Array.isArray(data) ? (data as MapRow[]) : [];
  return ok({
    points: rows.slice(0, MAP_LIMIT).map((r) => ({ ...shapeMapPoint(r), marker_item: mapMarkerItem(r) })),
    truncated: rows.length > MAP_LIMIT,
  }, req, 200, { "Cache-Control": "private, no-store" });
}

// ─── Список видів для вибору назви (ADR-018 §18.3: назва — тільки з довідника) ──

/** GET v1-picks/species → { data: { species: [{ id, name_label, latin_label }], unknown_label } } */
export async function handlePickSpecies(req: Request, deps: PicksDeps): Promise<Response> {
  const { data, error } = await deps.db
    .from("mushroom_catalog")
    .select("id, name_ua, name_lat")
    .order("name_ua");
  if (error) dbFail("mushroom_catalog select", error);
  const rows = (data ?? []) as Array<{ id: string; name_ua: string; name_lat: string | null }>;
  return ok(
    {
      species: rows.map((r) => ({ id: r.id, name_label: r.name_ua, latin_label: r.name_lat ?? null })),
      // Варіант «Не знаю, що це» — така точка може бути лише приватною.
      unknown_label: UNKNOWN_SPECIES_LABEL,
    },
    req,
    200,
    { "Cache-Control": "private, max-age=3600" },
  );
}

const DATE_FORMAT = new Intl.DateTimeFormat("uk-UA", {
  timeZone: "Europe/Kyiv",
  day: "numeric",
  month: "long",
  year: "numeric",
});

/** «10 листопада 2026 р.» — дата за київським часом. */
export function dateLabel(iso: unknown): string | null {
  if (typeof iso !== "string") return null;
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? null : DATE_FORMAT.format(d);
}

interface CardRow extends MapRow {
  description: string | null;
  photo_path: string | null;
  taken_at: string | null;
  twin_alert?: boolean | null;
  confirmations?: number | null;
  last_confirmed_at?: string | null;
  confirmed_by_me?: boolean | null;
  /** Фото приховано після скарг (`photo_path` тоді має лише автор). */
  photo_hidden?: boolean | null;
  photo_reported_by_me?: boolean | null;
  /** Що ШІ на телефоні побачив на фото; null — не перевіряли. */
  photo_check?: string | null;
  species_match?: boolean | null;
  shared_with?: { user_id: string; handle: string | null; avatar: unknown; active?: boolean }[] | null;
}

/** «Підтвердили N грибників, останнє — <дата>» (ADR-019 §19.5 п.5); без підтверджень — null. */
export function confirmedLabel(count: number, lastIso: string | null | undefined): string | null {
  if (!count || count <= 0) return null;
  const m10 = count % 10, m100 = count % 100;
  const word = m10 === 1 && m100 !== 11 ? "грибник" : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) ? "грибники" : "грибників";
  const verb = m10 === 1 && m100 !== 11 ? "Підтвердив" : "Підтвердили";
  const last = dateLabel(lastIso);
  return `${verb} ${count} ${word}${last ? `, останнє — ${last}` : ""}`;
}

/**
 * Дії автора над своєю точкою (B3.4) — вирішує сервер, клієнт лише показує кнопки:
 * зробити публічною (лише з видом; ліміти перевіряє PATCH) або приватною, змінити опис, видалити.
 */
export function ownPickActions(row: { pick_type: string; species_id: string | null }): string[] {
  const visibility = row.pick_type === "public" ? ["make_private"] : row.species_id ? ["make_public"] : [];
  // «Поділитися з другом» — лише приватна (публічну й так бачать усі; B9.4)
  const share = row.pick_type === "private" ? ["share"] : [];
  // «Відкрити в Google Картах» — своє місце в звичній карті (маршрут, збереження); замість файлу-експорту (B6.1)
  return ["open_in_maps", ...share, ...visibility, "edit_description", "delete"];
}

/**
 * Дії з чужою точкою: `reply_found` — відповісти своєю знахідкою (ADR-019 §19.5). Кнопку бачить лише той,
 * хто справді може: акаунт (не гість), публічні точки дозволено (рівень «Лісовик»+, тижневий ліміт),
 * точку ще не підтвердив і має спроби. Збій перевірки — кнопки просто немає.
 */
async function foreignPickActions(deps: PicksDeps, user: AuthUser, row: CardRow): Promise<string[]> {
  // Поширена мені точка: лише відкрити в картах; переслати далі не можна (ADR-021 §21.5).
  if (row.shared_from !== undefined && row.shared_from !== null) return ["open_in_maps"];
  if (user.isAnonymous || row.pick_type !== "public" || row.confirmed_by_me === true) return [];
  try {
    const [confirm, create] = await Promise.all([
      deps.db.rpc("can_confirm_pick", { p_user_id: user.id, p_target_id: row.id, p_species_id: row.species_id }),
      deps.db.rpc("can_create_pick", { p_user_id: user.id, p_visibility: "public" }),
    ]);
    const canConfirm = !confirm.error && (confirm.data as { allowed?: boolean } | null)?.allowed === true;
    const limit = Array.isArray(create.data) ? create.data[0] : create.data;
    const canCreate = !create.error && (limit as { allowed?: boolean } | null)?.allowed === true;
    return canConfirm && canCreate ? ["reply_found"] : [];
  } catch (err) {
    logProviderFailure("warn", "[v1-picks] reply_found check failed:", err);
    return [];
  }
}

export async function handlePickCard(
  req: Request,
  pickId: string,
  user: AuthUser,
  deps: PicksDeps,
): Promise<Response> {
  const regionId = await requestedRegion(deps.db, user.id, new URL(req.url));

  const { data, error } = await deps.db.rpc("get_pick_card_guarded", {
    p_user_id: user.id,
    p_region_id: regionId,
    p_pick_id: pickId,
  });
  if (error) { if ((error as {message?:string}).message==="outside_home_region") throw new HttpError(403,"outside_home_region","Область більше не доступна"); dbFail("get_pick_card_guarded",error); }
  // Чужа приватна, відхилена чи видалена точка відповідає так само, як неіснуюча.
  if (!data) throw new HttpError(404, "pick_not_found", "Точку не знайдено");
  const row = data as CardRow;
  const mine = row.is_mine === true;
  const foreignPublic = !mine && row.pick_type === "public";
  const reported = foreignPublic && row.photo_reported_by_me === true;
  const canReport = foreignPublic && !user.isAnonymous && !!row.photo_path && !reported;
  const actions = mine ? ownPickActions(row) : await foreignPickActions(deps, user, row);

  let photoUrl: string | null = null;
  if (row.photo_path) {
    const signed = await deps.storage.createSignedUrl(row.photo_path, PHOTO_URL_TTL_S);
    if (signed.error || !signed.data) {
      logProviderFailure("warn", "[v1-picks] could not sign photo url:", signed.error);
    } else {
      photoUrl = signed.data.signedUrl;
    }
  }

  return ok({
    ...shapeMapPoint(row),
    description: row.description ?? null,
    // Підтвердження відповіддю знахідкою (B3.8); двійник — попередження лишається і на зеленій точці.
    confirmed_label: confirmedLabel(Number(row.confirmations ?? 0), row.last_confirmed_at),
    confirmed_by_me: row.confirmed_by_me === true,
    twin_warning_label: row.twin_alert === true && row.pick_type === "public"
      ? "Схожий на отруйного двійника — перевірте кожен гриб самі"
      : null,
    date_label: dateLabel(row.taken_at),
    // Точний час зйомки — лише автору.
    captured_at: mine ? row.taken_at : null,
    photo_url: photoUrl,
    photo_thumbnail_only: !!row.photo_path?.endsWith("-thumb.jpg"),
    // Приховане після скарг фото (саму точку скарги не змінюють).
    photo_hidden_label: row.photo_hidden !== true
      ? null
      : mine
      ? "Це фото бачите лише ви: на нього поскаржилися кілька людей"
      : "Фото приховано після скарг",
    photo_reported_label: reported ? "Вашу скаргу на фото враховано" : null,
    photo_report_reasons: canReport ? PHOTO_REPORT_REASONS : [],
    // ШІ на телефоні не впевнений або назвав інший вид; підтверджену людьми точку не позначаємо.
    species_check_label: row.pick_type === "public" && row.verification_status !== "verified" &&
        (row.photo_check === "unclear" || (row.photo_check === "mushroom" && row.species_match === false))
      ? "Вид не підтверджено: ШІ не впевнений, що це саме цей гриб"
      : null,
    // Перед публікацією застосунок має перевірити фото ШІ на телефоні й надіслати результат у PATCH.
    photo_check_needed: mine && row.pick_type === "private" && row.photo_check !== "mushroom" && row.photo_check !== "unclear",
    disclaimer_label: row.pick_type === "public" ? PHOTO_DISCLAIMER : null,
    // Що можна зробити: автор — зі своєю точкою (B3.4); інший — «Я теж знайшов тут» (B3.8b), якщо сервер
    // дозволяє (рівень, тижневий ліміт, спроби); `report_photo` — скарга лише на фото.
    actions: canReport ? [...actions, "report_photo"] : actions,
    // З ким автор поділився своєю приватною точкою (B9.4) — лише автору.
    ...(mine && row.pick_type === "private"
      ? {
        shared_with: (row.shared_with ?? []).map((s) => ({ user_id: s.user_id, handle: s.handle, avatar: s.avatar ?? null })),
        shared_with_label: sharedWithLabel((row.shared_with ?? []).length),
      }
      : {}),
  }, req, 200, { "Cache-Control": "private, no-store" });
}
