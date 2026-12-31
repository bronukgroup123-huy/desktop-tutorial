// ============================================================================
// Зсув публічної точки в межах того самого лісу (ADR-019 §19.6)
//
// Контур лісу навколо точки надсилає телефон (у БД ліси є не для всіх областей). Він недовірений, але
// впливає лише на те, де чужі побачать власну точку автора; хибний контур просто не враховується.
//
// Порядок вибору (`chooseDisplay`) тримає різних зсувів якнайменше: інакше кілька точок одного місця
// дозволили б «усереднити» справжнє (ADR-018 §18.5).
//
// Чисті функції, тестуються без мережі.
// ============================================================================

import { destinationPoint, distanceM, FUZZ_MAX_M, FUZZ_MIN_M, type FuzzOffset } from "./fuzz.ts";

type Ring = Array<[number, number]>; // [lng, lat]
export interface LatLng {
  lat: number;
  lng: number;
}
export interface KnownDisplay extends LatLng {
  /** Де показано саму сусідню точку. */
  label_lat: number;
  label_lng: number;
  shift_m: number;
  own: boolean;
}

const MAX_RINGS = 60;
const MAX_POINTS = 4000;
/** Далі від точки контур не потрібен: телефон надсилає квадрат ~1×1 км. */
const MAX_REACH_M = 1500;
/** Похибка GPS і спрощення контурів (ADR-019 §19.1). */
const EDGE_TOLERANCE_M = 35;
/** Стільки різних зсувів автор може мати в межах 500 м; далі — лише наявні. */
const MAX_SHIFTS_NEARBY = 3;
/** Найменший зсув у малому гаї. Ще менший видав би саме місце, тож тоді — звичайний зсув. */
export const GROVE_MIN_M = 50;

const M_PER_DEG = 111_320;

/** Точки кільця в метрах відносно [at]. */
const local = (at: LatLng, lng: number, lat: number): [number, number] => [
  (lng - at.lng) * M_PER_DEG * Math.cos((at.lat * Math.PI) / 180),
  (lat - at.lat) * M_PER_DEG,
];

function insideRing(ring: Ring, p: LatLng): boolean {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if ((yi > p.lat) !== (yj > p.lat) && p.lng < ((xj - xi) * (p.lat - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

/** Точка в лісі: у зовнішньому контурі й не на галявині. */
export function insideForest(contour: Ring[], p: LatLng): boolean {
  return insideRing(contour[0], p) && !contour.slice(1).some((hole) => insideRing(hole, p));
}

function distanceToEdges(contour: Ring[], p: LatLng): number {
  let best = Infinity;
  for (const ring of contour) {
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [ax, ay] = local(p, ...ring[j]), [bx, by] = local(p, ...ring[i]);
      const dx = bx - ax, dy = by - ay;
      const len = dx * dx + dy * dy;
      const t = len === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len));
      best = Math.min(best, Math.hypot(ax + t * dx, ay + t * dy));
    }
  }
  return best;
}

/** Контур із тіла запиту: `[[[lng, lat], …], …дірки]`. Хибний або не навколо точки — `null`, а не відмова. */
export function parseForestContour(raw: unknown, at: LatLng): Ring[] | null {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_RINGS) return null;
  let points = 0;
  const contour: Ring[] = [];
  for (const ring of raw) {
    if (!Array.isArray(ring) || ring.length < 3 || (points += ring.length) > MAX_POINTS) return null;
    const out: Ring = [];
    for (const p of ring) {
      if (!Array.isArray(p) || p.length !== 2 || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) return null;
      const [x, y] = local(at, p[0], p[1]);
      if (Math.abs(x) > MAX_REACH_M || Math.abs(y) > MAX_REACH_M) return null;
      out.push([p[0], p[1]]);
    }
    contour.push(out);
  }
  return insideForest(contour, at) || distanceToEdges(contour, at) <= EDGE_TOLERANCE_M ? contour : null;
}

const rounded = (p: LatLng): LatLng => ({ lat: Number(p.lat.toFixed(6)), lng: Number(p.lng.toFixed(6)) });

/** Перша точка лісу за 300–500 м: кут і відстань починаються з серверного HMAC, далі — сталий перебір. */
function shiftInForest(at: LatLng, contour: Ring[], start: FuzzOffset): LatLng | null {
  const span = FUZZ_MAX_M - FUZZ_MIN_M;
  const first = (start.distanceM - FUZZ_MIN_M) / span;
  for (let i = 0; i < 180; i++) {
    const p = rounded(destinationPoint(at.lat, at.lng, start.bearingDeg + i * 137.508, FUZZ_MIN_M + ((first + i * 0.618) % 1) * span));
    if (insideForest(contour, p)) return p;
  }
  return null;
}

/** Малий гай: найдальше місце всередині нього, але не ближче [GROVE_MIN_M]. */
function farthestInGrove(at: LatLng, contour: Ring[], start: FuzzOffset): LatLng | null {
  for (let d = 290; d >= GROVE_MIN_M; d -= 20) {
    for (let i = 0; i < 48; i++) {
      const p = rounded(destinationPoint(at.lat, at.lng, start.bearingDeg + i * 7.5, d));
      if (insideForest(contour, p)) return p;
    }
  }
  return null;
}

/**
 * Малий гай, де автор уже має мітку: показати біля неї. Спільний зсув тут не годиться: гай тісний, тож зсуви
 * розходилися б у різні боки, а середнє міток збігалося б зі справжнім місцем. Відступ 8–24 м від мітки — щоб
 * позначки не накривали одна одну; від справжнього місця він не залежить.
 */
function besideLabel(at: LatLng, contour: Ring[], known: KnownDisplay[], start: FuzzOffset): LatLng | null {
  for (const k of known) {
    for (let i = 0; i < 12; i++) {
      const bearing = start.bearingDeg + (Math.round((at.lat + at.lng) * 1e6) + i) * 137.508;
      const p = rounded(destinationPoint(k.label_lat, k.label_lng, bearing, 8 + (i * 5) % 17));
      if (insideForest(contour, p) && distanceM(at.lat, at.lng, p.lat, p.lng) >= GROVE_MIN_M) return p;
    }
  }
  return null;
}

/**
 * Де показати публічну точку. `known` — зсуви цього автора поруч, від найближчого; `start` — HMAC-зсув місцевості.
 *  1. ця точка вже була публічною — те саме місце, хоч би де воно було;
 *  2. зсув сусідньої точки, якщо він 300–500 м і лишається в лісі;
 *  3. новий зсув у лісі, поки різних зсувів поруч небагато;
 *  4. малий гай — біля мітки, яку автор тут уже має, а перша точка — найдальше місце гаю;
 *  5. контуру немає (поза лісом, старий застосунок) — зсув сусіда або звичайний.
 */
export function chooseDisplay(at: LatLng, contour: Ring[] | null, known: KnownDisplay[], start: FuzzOffset): LatLng {
  const own = known.find((k) => k.own);
  if (own) return { lat: own.lat, lng: own.lng };
  const pick = (k: KnownDisplay | undefined): LatLng | null => k ? { lat: k.lat, lng: k.lng } : null;
  const full = known.filter((k) => k.shift_m >= 300);
  const usual = () => pick(full[0]) ?? rounded(destinationPoint(at.lat, at.lng, start.bearingDeg, start.distanceM));
  if (!contour) return usual();
  const shared = pick(full.find((k) => insideForest(contour, k)));
  if (shared) return shared;
  const few = known.length < MAX_SHIFTS_NEARBY;
  return (few ? shiftInForest(at, contour, start) : null) ?? besideLabel(at, contour, known, start) ??
    (few ? farthestInGrove(at, contour, start) : null) ?? usual();
}
