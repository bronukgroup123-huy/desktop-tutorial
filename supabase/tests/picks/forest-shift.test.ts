import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import { chooseDisplay, GROVE_MIN_M, insideForest, type KnownDisplay, parseForestContour } from "../../functions/_shared/picks/forest-shift.ts";
import { destinationPoint, distanceM, fuzzOffset } from "../../functions/_shared/picks/fuzz.ts";

const AT = { lat: 50.25, lng: 28.66 };
const start = { bearingDeg: 200, distanceM: 400 };
type C = Array<Array<[number, number]>>;

/** Прямокутник у метрах відносно точки: [захід, південь, схід, північ]. */
function box(w: number, s: number, e: number, n: number): Array<[number, number]> {
  const p = (x: number, y: number): [number, number] => [
    AT.lng + x / (111_320 * Math.cos((AT.lat * Math.PI) / 180)),
    AT.lat + y / 111_320,
  ];
  return [p(w, s), p(e, s), p(e, n), p(w, n)];
}
const shiftOf = (p: { lat: number; lng: number }) => distanceM(AT.lat, AT.lng, p.lat, p.lng);
const known = (bearing: number, d: number, own = false): KnownDisplay => {
  const p = destinationPoint(AT.lat, AT.lng, bearing, d); // сусід — на тому самому місці
  return { ...p, label_lat: p.lat, label_lng: p.lng, shift_m: d, own };
};

Deno.test("зсув у лісі: 300–500 м, у контурі й не на галявині, для будь-якого початкового кута", async () => {
  const contour: C = [box(-600, -600, 600, 600), box(-600, 100, 600, 450), box(120, -500, 600, 100)];
  for (let i = 0; i < 200; i++) {
    const p = chooseDisplay(AT, contour, [], await fuzzOffset(`seed-${i}`, "s"));
    assert(insideForest(contour, p), `seed ${i}`);
    assert(shiftOf(p) >= 300 && shiftOf(p) <= 500, `seed ${i}: ${shiftOf(p)} m`);
  }
});

Deno.test("зсув у лісі: без контуру — як раніше; звичайний зсув, що вже в лісі, не змінюється", () => {
  const usual = chooseDisplay(AT, null, [], start);
  assert(Math.abs(shiftOf(usual) - 400) < 1);
  assertEquals(chooseDisplay(AT, [box(-600, -600, 600, 600)], [], start), usual);
});

Deno.test("малий гай: найдальше місце всередині; замалий — звичайний зсув, а не саме місце", () => {
  const grove: C = [box(-20, -20, 200, 20)];
  const p = chooseDisplay(AT, grove, [], start);
  assert(insideForest(grove, p) && shiftOf(p) > 170 && shiftOf(p) < 205, `${shiftOf(p)} m`);
  const tiny: C = [box(-15, -15, 15, 15)];
  assert(shiftOf(chooseDisplay(AT, tiny, [], start)) >= 300);
  assert(GROVE_MIN_M >= 50);
});

Deno.test("різних зсувів якнайменше: своє попереднє місце, далі зсув сусіда, після трьох — лише наявні", () => {
  const strip: C = [box(-20, -20, 600, 20)]; // ліс лише на схід
  const east = known(90, 420), west = known(270, 350), north = known(0, 380), near = known(90, 120);
  const same = (k: KnownDisplay) => ({ lat: k.lat, lng: k.lng });
  assertEquals(chooseDisplay(AT, strip, [known(270, 350, true), east], start), same(west)); // та сама точка — те саме місце
  assertEquals(chooseDisplay(AT, strip, [west, east], start), same(east));
  const fresh = chooseDisplay(AT, strip, [west], start);
  assert(insideForest(strip, fresh) && shiftOf(fresh) >= 300);
  assertEquals(chooseDisplay(AT, strip, [west, north, known(180, 333)], start), same(west));
  // малий зсув із гаю не переноситься туди, де можна 300–500 м, і на точку поза лісом
  assert(shiftOf(chooseDisplay(AT, strip, [near], start)) >= 300);
  assert(shiftOf(chooseDisplay(AT, null, [near], start)) >= 300);
});

/** Багато точок одного місця, розкид GPS до ~40 м: мітки не мають видавати місце ні окремо, ні в середньому. */
Deno.test("середнє міток автора не збігається зі справжнім місцем — у лісі, смузі, гаї", async () => {
  const cosLat = Math.cos((AT.lat * Math.PI) / 180);
  const forests: Array<[C, number]> = [
    [[box(-600, -600, 600, 600)], 250],
    [[box(-60, -60, 600, 60)], 150],
    [[box(-60, -60, 600, 600)], 150],
    [[box(-130, -130, 130, 130)], 60],
    [[box(-60, -130, 60, 130)], 60],
  ];
  for (const [forest, least] of forests) {
    for (let author = 0; author < 60; author++) {
      const picks: Array<{ at: { lat: number; lng: number }; p: { lat: number; lng: number }; d: number; b: number }> = [];
      const start = await fuzzOffset(`author-${author}`, "s");
      for (let i = 0; i < 20; i++) {
        const r = await fuzzOffset(`gps-${author}-${i}`, "s");
        const at = destinationPoint(AT.lat, AT.lng, r.bearingDeg, (r.distanceM - 303) / 5);
        const near = [...picks].sort((a, b) => distanceM(at.lat, at.lng, a.at.lat, a.at.lng) - distanceM(at.lat, at.lng, b.at.lat, b.at.lng));
        const shifts = near.filter((k, n) => near.findIndex((o) => Math.abs(o.d - k.d) < 5 && Math.abs(o.b - k.b) < 3) === n).slice(0, 5);
        const p = chooseDisplay(at, forest, shifts.map((k) => ({
          ...destinationPoint(at.lat, at.lng, k.b, k.d), label_lat: k.p.lat, label_lng: k.p.lng, shift_m: k.d, own: false,
        })), start);
        const d = distanceM(at.lat, at.lng, p.lat, p.lng);
        assert(d >= GROVE_MIN_M - 1, `${d} m`);
        assert(insideForest(forest, p));
        picks.push({ at, p, d, b: ((Math.atan2((p.lng - at.lng) * cosLat, p.lat - at.lat) * 180) / Math.PI + 360) % 360 });
      }
      const mean = (f: (x: (typeof picks)[0]) => number) => picks.reduce((s, x) => s + f(x), 0) / picks.length;
      const off = distanceM(mean((x) => x.p.lat), mean((x) => x.p.lng), mean((x) => x.at.lat), mean((x) => x.at.lng));
      assert(off >= least, `автор ${author}: середнє за ${off} м`);
    }
  }
});

Deno.test("контур із запиту: навколо точки (похибка до 35 м), без зайвих розмірів і нечислових значень", () => {
  assert(parseForestContour([box(-300, -300, 300, 300)], AT));
  assert(parseForestContour([box(25, -300, 300, 300)], AT)); // за 25 м від краю
  assertEquals(parseForestContour([box(80, -300, 300, 300)], AT), null);
  assertEquals(parseForestContour([box(-300, -300, 300, 300), box(-100, -100, 100, 100)], AT), null); // посеред галявини
  assertEquals(parseForestContour([box(-3000, -300, 300, 300)], AT), null);
  const at = [AT.lng, AT.lat];
  for (
    const bad of [undefined, null, "x", {}, [], [[]], [[at, at]], [[at, at, [NaN, 1]]], [[at, at, ["1", 2]]], [[at, at, [1, 2, 3]]],
      [Array.from({ length: 4001 }, () => at)], Array.from({ length: 61 }, () => box(-300, -300, 300, 300))]
  ) assertEquals(parseForestContour(bad, AT), null);
});
