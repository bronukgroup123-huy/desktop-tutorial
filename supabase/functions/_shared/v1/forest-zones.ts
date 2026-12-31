import { requestedRegion } from "./region-access.ts";
// ============================================================================
// GET v1-forest-zones — полігони лісів тільки в межах Home Region
// (BACKEND_PLAN B1.2, ADR-015 §15.2)
//
// Query: bbox=minLng,minLat,maxLng,maxLat (опційно) · z=0..22 (опційно) · limit=1..10000
// 200 { data: FeatureCollection } · 400 invalid_bbox / bbox_too_large / invalid_zoom /
// invalid_limit · 401 · 404 me_not_found · 409 home_region_required · 429 · 500
// ============================================================================

import { logProviderFailure } from "../log-safe.ts";
import {
  assertMethod,
  HttpError,
  ok,
  requireLimitedUser,
  type TokenVerifier,
  type UsersReadDb,
} from "../http.ts";
import { buildCorsHeaders } from "../cors.ts";
import { etagFor } from "./regions.ts";

/** Максимальний розмір bbox у градусах (найбільша область України ≈ 4.5° × 3°). */
export const MAX_BBOX_LNG_SPAN = 8;
export const MAX_BBOX_LAT_SPAN = 6;
export const DEFAULT_LIMIT = 5000;
export const MAX_LIMIT = 10000;

export { FOREST_TYPE_STYLE, forestTypeStyle, UNKNOWN_FOREST_STYLE } from "./forest-styles.ts";
import { forestTypeStyle } from "./forest-styles.ts";

export interface ForestZonesQuery {
  bbox: [number, number, number, number] | null;
  zoom: number | null;
  limit: number;
}

const NUM = String.raw`-?\d+(?:\.\d+)?`;
const BBOX_RE = new RegExp(`^${NUM},${NUM},${NUM},${NUM}$`);

export function parseForestZonesQuery(url: URL): ForestZonesQuery {
  const p = url.searchParams;

  let bbox: ForestZonesQuery["bbox"] = null;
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

  let zoom: number | null = null;
  const rawZ = p.get("z");
  if (rawZ !== null) {
    zoom = Number(rawZ);
    if (!Number.isInteger(zoom) || zoom < 0 || zoom > 22) {
      throw new HttpError(400, "invalid_zoom", "z — ціле число 0..22");
    }
  }

  let limit = DEFAULT_LIMIT;
  const rawLimit = p.get("limit");
  if (rawLimit !== null) {
    limit = Number(rawLimit);
    if (!Number.isInteger(limit) || limit < 1 || limit > MAX_LIMIT) {
      throw new HttpError(400, "invalid_limit", `limit — ціле число 1..${MAX_LIMIT}`);
    }
  }

  return { bbox, zoom, limit };
}

/** Допуск спрощення геометрії (градуси) за масштабом карти: дрібний масштаб — грубіше. */
export function toleranceForZoom(zoom: number | null): number {
  if (zoom === null || zoom >= 12) return 0;
  if (zoom >= 10) return 0.0002;
  if (zoom >= 8) return 0.0008;
  return 0.002;
}

interface Feature {
  type: "Feature";
  id?: unknown;
  geometry: unknown;
  properties: Record<string, unknown>;
}

/** Додає type_label / type_color до кожного полігону. */
export function shapeForestZones(raw: unknown): { type: "FeatureCollection"; features: Feature[] } {
  const features = (raw && typeof raw === "object" && Array.isArray((raw as { features?: unknown }).features))
    ? (raw as { features: Feature[] }).features
    : [];
  return {
    type: "FeatureCollection",
    features: features.map((f) => {
      const style = forestTypeStyle(f.properties?.forest_type);
      return {
        ...f,
        properties: { ...f.properties, type_label: style.label, type_color: style.color },
      };
    }),
  };
}

export interface ForestZonesDb extends UsersReadDb {
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function handleForestZones(
  req: Request,
  deps: { db: ForestZonesDb; verify: TokenVerifier },
): Promise<Response> {
  assertMethod(req, ["GET"]);
  // deno-lint-ignore no-explicit-any
  const user = await requireLimitedUser(deps.db as any, req, deps.verify, "v1-forest-zones");
  const regionId = await requestedRegion(deps.db, user.id, new URL(req.url));
  const q = parseForestZonesQuery(new URL(req.url));

  const { data, error } = await deps.db.rpc("get_forest_zones_geojson_region_guarded", {
    p_user_id: user.id,
    p_region_id: regionId,
    p_min_lng: q.bbox?.[0] ?? null,
    p_min_lat: q.bbox?.[1] ?? null,
    p_max_lng: q.bbox?.[2] ?? null,
    p_max_lat: q.bbox?.[3] ?? null,
    p_max_features: q.limit,
    p_tolerance: toleranceForZoom(q.zoom),
  });
  if (error) {
    if ((error as { message?: string }).message === "outside_home_region") throw new HttpError(403,"outside_home_region","Область більше не доступна");
    logProviderFailure("error", "[v1-forest-zones] rpc failed:", error);
    throw new HttpError(500, "db_error", "Не вдалося завантажити ліси");
  }

  const fc = shapeForestZones(data);
  console.log(`[v1-forest-zones] region=${regionId} features=${fc.features.length} z=${q.zoom ?? "-"}`);

  // Застосунок зберігає ліси області на телефоні й перевіряє, чи вони змінились,
  // через If-None-Match: без змін → 304 без тіла (офлайн-карта, B1.2/ADR-010).
  const etag = await etagFor(JSON.stringify(fc));
  const cacheHeaders = { "ETag": etag, "Cache-Control": "private, no-cache" };
  if (req.headers.get("If-None-Match") === etag) {
    return new Response(null, { status: 304, headers: { ...buildCorsHeaders(req), ...cacheHeaders } });
  }
  return ok(fc, req, 200, cacheHeaders);
}
