import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import {
  buildSeries,
  computeGDD,
  computeSoilState,
  fetchWeatherSeries,
  type OpenMeteoResponse,
  pressureTrendFromDiff,
  weatherAsOf,
} from "../../functions/_shared/forecast/weather.ts";

Deno.test("computeSoilState: dry", () => {
  assertEquals(computeSoilState(3, 5, 20, 0.2), "dry");
});

Deno.test("computeSoilState: waterlogged", () => {
  assertEquals(computeSoilState(70, 100, 0, 0.9), "waterlogged");
});

Deno.test("computeSoilState: wet", () => {
  assertEquals(computeSoilState(30, 50, 0, 0.7), "wet");
});

Deno.test("computeSoilState: normal", () => {
  assertEquals(computeSoilState(10, 20, 5, 0.5), "normal");
});

Deno.test("computeGDD: базовий випадок", () => {
  // 3 дні: (10+5)/2=7.5 → 2.5; (15+8)/2=11.5 → 6.5; (20+12)/2=16 → 11
  // sum - base 5 each: 2.5 + 6.5 + 11 = 20
  const gdd = computeGDD([10, 15, 20], [5, 8, 12], 5);
  assertEquals(gdd, 20);
});

Deno.test("computeGDD: холодні дні не дають GDD", () => {
  const gdd = computeGDD([4, 3, 2], [1, 0, -2], 5);
  assertEquals(gdd, 0);
});

// ─── Стан погоди на день D (ряд: минулі дні + прогноз) ─────────────────────


/** 30 сухих минулих днів, сьогодні сухо, злива 25 мм на 3-й день прогнозу. */
function openMeteo(): OpenMeteoResponse {
  const start = Date.parse("2026-08-01T00:00:00Z");
  const days = 37; // 30 минулих + сьогодні + 6 днів прогнозу
  const time = Array.from({ length: days }, (_, i) => new Date(start + i * 86_400_000).toISOString().slice(0, 10));
  const hours = time.flatMap((d) => Array.from({ length: 24 }, (_, h) => `${d}T${String(h).padStart(2, "0")}:00`));
  const precip = Array(days).fill(0);
  precip[33] = 25; // сьогодні — індекс 30
  return {
    hourly: {
      time: hours,
      temperature_2m: hours.map((_, i) => (Math.floor(i / 24) >= 30 ? 20 : 15)),
      relative_humidity_2m: Array(hours.length).fill(70),
      precipitation: Array(hours.length).fill(0),
      pressure_msl: hours.map((_, i) => 1015 - (i % 24) * 0.1), // за добу −2.3 гПа
      soil_moisture_0_to_7cm: Array(hours.length).fill(0.3),
    },
    daily: {
      time,
      temperature_2m_max: Array(days).fill(22),
      temperature_2m_min: Array(days).fill(10),
      precipitation_sum: precip,
    },
  };
}

Deno.test("buildSeries: код погоди WMO за добу — у погоду дня (сцена з грибом)", () => {
  const data = openMeteo();
  data.daily.weather_code = data.daily.time.map((_, k) => (k === 30 ? 61 : 0));
  const s = buildSeries(data, 30, new Date("2026-08-31T09:00:00Z"))!;
  assertEquals(weatherAsOf(s, "2026-08-31").day?.code, 61);
  assertEquals(weatherAsOf(s, "2026-09-01").day?.code, 0);
});

Deno.test("weatherAsOf: «сьогодні» не бачить дощів наступних днів прогнозу", () => {
  const s = buildSeries(openMeteo(), 30, new Date("2026-08-31T09:00:00Z"))!;
  assertEquals(s.today, "2026-08-31");
  const today = weatherAsOf(s, "2026-08-31");
  assertEquals(today.rain7d, 0);
  assertEquals(today.droughtDays, 31);
  assertEquals(today.daysAfterRain, 999);
  assertEquals(today.tempAvg7d, 15 + 5 / 7); // 6 минулих днів по 15° + сьогодні 20°
  const { hours: _hours, ...day } = today.day!;
  assertEquals(day, { date: "2026-08-31", tempMin: 10, tempMax: 22, rain: 0, humidity: 70, daysAhead: 0, code: null, sunrise: null, sunset: null, daylightMin: null });
});

Deno.test("weatherAsOf: день прогнозу бачить дощ, що випав до нього", () => {
  const s = buildSeries(openMeteo(), 30, new Date("2026-08-31T09:00:00Z"))!;
  const rainDay = weatherAsOf(s, "2026-09-03");
  assertEquals(rainDay.rain1d, 25);
  assertEquals(rainDay.daysAfterRain, 0);
  const later = weatherAsOf(s, "2026-09-06");
  assertEquals(later.daysAfterRain, 3);
  assertEquals(later.rain7d, 25);
  assertEquals(later.day?.daysAhead, 6);
});

Deno.test("weatherAsOf: день поза рядом → погода недоступна", () => {
  const s = buildSeries(openMeteo(), 30, new Date())!;
  assertEquals(weatherAsOf(s, "2026-09-20").source, "unavailable");
});

Deno.test("weatherAsOf: тренд тиску — за добу цього дня", () => {
  const s = buildSeries(openMeteo(), 30, new Date())!;
  assertEquals(weatherAsOf(s, "2026-08-31").pressureTrend, "smooth_decline_before_rain");
  assertEquals(pressureTrendFromDiff(3), "rising");
  assertEquals(pressureTrendFromDiff(-5), "falling");
  assertEquals(pressureTrendFromDiff(0), "stable");
});

Deno.test("buildSeries: доба переходу на зимовий час (25 год) групується за датою", () => {
  const r = openMeteo();
  r.hourly.time.splice(24, 0, "2026-08-02T02:00"); // зайва година в 2-й день
  r.hourly.temperature_2m.splice(24, 0, 15);
  r.hourly.relative_humidity_2m.splice(24, 0, 70);
  r.hourly.precipitation.splice(24, 0, 0);
  r.hourly.pressure_msl.splice(24, 0, 1015);
  r.hourly.soil_moisture_0_to_7cm.splice(24, 0, 0.3);
  const s = buildSeries(r, 30, new Date())!;
  assertEquals(s.dates.length, 37);
  assertEquals(s.tmean[30], 20);
});

Deno.test("buildSeries: кілька годин — не доба: день прогнозу без добових значень не показуємо", () => {
  // Останній день без добових підсумків; [hours] — скільки його годин прийшло, [dup] — повторена та сама година.
  const lastDay = (hours: number, dup = false) => {
    const r = openMeteo();
    const from = 36 * 24;
    for (const k of ["temperature_2m_max", "temperature_2m_min", "precipitation_sum"] as const) (r.daily[k] as Array<number | null>)[36] = null;
    r.hourly.time = dup
      ? r.hourly.time.map((t, i) => (i >= from ? r.hourly.time[from] : t))
      : r.hourly.time.slice(0, from + hours);
    r.hourly.temperature_2m = r.hourly.temperature_2m.slice(0, r.hourly.time.length);
    r.hourly.precipitation = r.hourly.precipitation.slice(0, r.hourly.time.length);
    return buildSeries(r, 30, new Date())!.dates.length;
  };
  assertEquals([lastDay(1), lastDay(12), lastDay(24, true)], [36, 36, 36]);
  // звичайна доба — рівно 24 години: у бракуючу могла бути злива
  assertEquals([lastDay(23), lastDay(24)], [36, 37]);
});

Deno.test("buildSeries: доба переходу часу — саме її години, а не «приблизно доба»", () => {
  const all = Array.from({ length: 24 }, (_, h) => String(h).padStart(2, "0"));
  // Останній день ряду — [date], без добових підсумків; у кожній годині 1 мм дощу.
  const rain = (date: string, hours: string[]) => {
    const r = openMeteo();
    const shift = Date.parse(`${date}T00:00:00Z`) - Date.parse(`${r.daily.time[36]}T00:00:00Z`);
    const move = (d: string) => new Date(Date.parse(`${d}T00:00:00Z`) + shift).toISOString().slice(0, 10);
    r.daily.time = r.daily.time.map(move);
    const from = 36 * 24;
    r.hourly.time = [...r.hourly.time.slice(0, from).map((t) => move(t.slice(0, 10)) + t.slice(10)), ...hours.map((h) => `${date}T${h}:00`)];
    for (const k of ["temperature_2m", "relative_humidity_2m", "precipitation", "pressure_msl", "soil_moisture_0_to_7cm"] as const) {
      r.hourly[k] = [...r.hourly[k].slice(0, from), ...hours.map(() => 1)];
    }
    for (const k of ["temperature_2m_max", "temperature_2m_min", "precipitation_sum"] as const) (r.daily[k] as Array<number | null>)[36] = null;
    return buildSeries(r, 30, new Date())!.precip[36];
  };
  const spring = all.filter((h) => h !== "03"), autumn = [...all.slice(0, 4), "03", ...all.slice(4)];
  assertEquals([rain("2026-03-29", spring), rain("2026-10-25", autumn), rain("2026-08-20", all)], [23, 25, 24]);
  // бракує години, зайва година або не та сама
  assertEquals([rain("2026-10-25", all), rain("2026-10-25", autumn.slice(1)), rain("2026-03-29", all)], [undefined, undefined, undefined]);
  assertEquals([rain("2026-08-20", spring), rain("2026-08-20", autumn), rain("2026-08-20", [...all.slice(1), "05"])], [undefined, undefined, undefined]);
});

Deno.test("buildSeries: порядок годин у відповіді не важить; чужі позначки часу й повтори — день без погодинних даних", () => {
  const day = 31, from = day * 24;
  const keys = ["time", "temperature_2m", "relative_humidity_2m", "precipitation", "pressure_msl", "soil_moisture_0_to_7cm"] as const;
  const base = openMeteo();
  for (let h = 0; h < 24; h++) base.hourly.temperature_2m[from + h] = h;
  const clean = buildSeries(base, 30, new Date())!;
  const at = (s: NonNullable<ReturnType<typeof buildSeries>>) => [s.tmean[day], s.humidity[day], s.pressureStart[day], s.pressureEnd[day], s.hours![s.dates[day]]];

  // Години навспак: тиск доби — від першої до останньої, а не від останньої до першої.
  const shuffled = structuredClone(base);
  for (const k of keys) (shuffled.hourly[k] as unknown[]).splice(from, 24, ...(base.hourly[k] as unknown[]).slice(from, from + 24).reverse());
  assertEquals(at(buildSeries(shuffled, 30, new Date())!), at(clean));
  assertEquals(weatherAsOf(buildSeries(shuffled, 30, new Date())!, clean.dates[day]).pressureTrend, weatherAsOf(clean, clean.dates[day]).pressureTrend);

  // Півгодинні, неповні, з поясом, неможлива година, повтор замість пропущеної — невідомо, що справжнє.
  const d = base.hourly.time[from].slice(0, 10);
  for (const bad of [`${d}T05:30`, `${d}T05`, `${d}T05:00Z`, `${d}T24:00`, `${d} 05:00`, `${d}T04:00`]) {
    const r = structuredClone(base);
    r.hourly.time[from + 5] = bad;
    r.hourly.temperature_2m[from + 5] = 90;
    const s = buildSeries(r, 30, new Date())!;
    assertEquals([s.tmean[day], s.hours![d], s.pressureStart[day]], [16, undefined, 1013], bad); // середнє — з добових
    assertEquals(s.hours![s.dates[day + 1]].h.length, 24, "решта днів не зачеплена");
  }
  // Просто бракує години — решта показується, але середнє — з добових.
  const gap = structuredClone(base);
  for (const k of keys) (gap.hourly[k] as unknown[]).splice(from + 5, 1);
  const g = buildSeries(gap, 30, new Date())!;
  assertEquals([g.tmean[day], g.hours![d].h.length], [16, 23]);
});

Deno.test("buildSeries: день, якого немає в календарі, не ламає решти", () => {
  const clean = buildSeries(openMeteo(), 30, new Date())!;
  const swap = (k: number, date: unknown) => {
    const r = openMeteo();
    const was = r.daily.time[k];
    (r.daily.time as unknown[])[k] = date;
    r.hourly.time = r.hourly.time.map((t) => t.startsWith(was) ? `${date}${t.slice(10)}` : t);
    return buildSeries(r, 30, new Date());
  };
  for (const bad of ["сьогодні", "2026-13-45", "2027-02-30", "2027-2-3", "", null]) {
    // минулий день — як день без даних: решта та сама
    const past = swap(10, bad)!;
    assertEquals([past.tmean[11], past.hours![past.dates[31]]], [clean.tmean[11], clean.hours![clean.dates[31]]], String(bad));
    // хибної дати клієнт не отримує: дні поспіль, відлік — цілі числа
    assertEquals(past.dates, clean.dates, String(bad));
    const recent = weatherAsOf(swap(28, bad)!, clean.dates[30], "open-meteo")!.recent!;
    assertEquals(recent.map((d) => [d.date, d.daysAhead]), clean.dates.slice(17, 31).map((d, k) => [d, k - 13]), String(bad));
    // день прогнозу — ряд закінчується перед ним; сьогодні — погоди немає
    assertEquals([swap(33, bad)!.dates, swap(30, bad)], [clean.dates.slice(0, 33), null], String(bad));
  }
  // справжні незвичні дні лишаються: високосний і дні переходу часу
  for (const good of ["2028-02-29", "2026-03-29", "2026-10-25"]) {
    const r = openMeteo(), was = [...r.daily.time], at = (k: number) => new Date(Date.parse(`${good}T00:00:00Z`) + (k - 33) * 86_400_000).toISOString().slice(0, 10);
    r.daily.time = was.map((_, k) => at(k));
    r.hourly.time = r.hourly.time.map((t) => at(was.indexOf(t.slice(0, 10))) + t.slice(10));
    assertEquals(buildSeries(r, 30, new Date())!.dates, r.daily.time, good);
  }
});

Deno.test("buildSeries: справжня дата не на своєму місці — дні однаково йдуть поспіль, її дані не беремо", () => {
  const clean = buildSeries(openMeteo(), 30, new Date())!;
  const r = openMeteo();
  r.daily.time[12] = r.daily.time[11]; // повтор попереднього дня
  r.daily.precipitation_sum[12] = 90;
  const s = buildSeries(r, 30, new Date())!;
  assertEquals([s.dates, s.precip], [clean.dates, clean.precip]);
  const future = openMeteo();
  future.daily.time[34] = "2028-02-29";
  assertEquals(buildSeries(future, 30, new Date())!.dates, clean.dates.slice(0, 34));
});

Deno.test("buildSeries: середня температура — не з однієї нічної години", () => {
  const r = openMeteo();
  const from = 30 * 24;
  for (let i = from + 1; i < from + 24; i++) r.hourly.time[i] = "2027-01-01T00:00"; // лишилась одна година доби
  r.hourly.temperature_2m[from] = 2;
  assertEquals(buildSeries(r, 30, new Date())!.tmean[30], 16); // (22 + 10) / 2
});

Deno.test("parseEnsemble: діапазон 10–90 перцентилів учасників по днях", async () => {
  const { parseEnsemble } = await import("../../functions/_shared/forecast/weather.ts");
  const members = (base: number[]) => Object.fromEntries(base.map((v, i) => [`precipitation_sum_member${String(i + 1).padStart(2, "0")}`, [v]]));
  const json = {
    daily: {
      time: ["2026-11-20"],
      precipitation_sum: [4],
      ...members([0, 1, 2, 3, 5, 8, 12, 20]),
      temperature_2m_max: [8], temperature_2m_max_member01: [6], temperature_2m_max_member02: [10], temperature_2m_max_member03: [9],
      temperature_2m_min: [2], temperature_2m_min_member01: [0], temperature_2m_min_member02: [3], temperature_2m_min_member03: [1],
    },
  };
  const r = parseEnsemble(json)["2026-11-20"];
  assertEquals([r.rainMin, r.rainMax], [1, 14]);
  assertEquals([r.tMin, r.tMax], [0, 10]);
  assertEquals(parseEnsemble({}), {});
});

Deno.test("buildSeries: години днів прогнозу (код, опади, температура) — у погоду дня; минулі дні — без годин", () => {
  const data = openMeteo();
  data.hourly.weather_code = data.hourly.time.map((t) => (t === "2026-08-31T19:00" ? 61 : 0));
  data.hourly.precipitation = data.hourly.time.map((t) => (t === "2026-08-31T19:00" ? 2.34 : 0));
  const s = buildSeries(data, 30, new Date("2026-08-31T09:00:00Z"))!;
  const hours = weatherAsOf(s, "2026-08-31").day?.hours!;
  assertEquals(hours.h.length, 24);
  assertEquals([hours.h[19], hours.code[19], hours.rain[19], hours.temp[19]], [19, 61, 2.3, 20]);
  assertEquals(weatherAsOf(s, "2026-08-30").day?.hours, null);
});

Deno.test("fetchWeatherSeries: завислий сервіс обривається в межах спільного часу, а не чекає без кінця", async () => {
  let calls = 0;
  const hang = (_: string, init?: RequestInit) => {
    calls++;
    return new Promise<Response>((_ok, fail) => init!.signal!.addEventListener("abort", () => fail(init!.signal!.reason)));
  };
  const started = Date.now();
  assertEquals(await fetchWeatherSeries(50, 30, hang, { attemptMs: 40, totalMs: 200 }), null);
  assertEquals(calls, 1); // пауза перед другою спробою вже довша за решту часу
  assertEquals(Date.now() - started < 2000, true);
});

Deno.test("fetchWeatherSeries: перша спроба невдала, друга — з відповіддю", async () => {
  let calls = 0;
  const flaky = () => Promise.resolve(++calls === 1 ? new Response("x", { status: 502 }) : Response.json({ daily: { time: [] }, hourly: {} }));
  await fetchWeatherSeries(50, 30, flaky);
  assertEquals(calls, 2);
});

Deno.test("buildSeries: порожнє значення — не «0 °C без дощу»", () => {
  const now = new Date("2026-08-31T09:00:00Z");
  const blank = (o: OpenMeteoResponse, day: number, hoursToo = true) => {
    const nul = null as unknown as number;
    o.daily.temperature_2m_max[day] = o.daily.temperature_2m_min[day] = o.daily.precipitation_sum[day] = nul;
    if (hoursToo) for (let h = day * 24; h < day * 24 + 24; h++) o.hourly.temperature_2m[h] = o.hourly.precipitation[h] = nul;
  };
  // Кінець прогнозу невідомий — цих днів немає, решта є.
  const tail = openMeteo();
  blank(tail, 35);
  blank(tail, 36);
  const s = buildSeries(tail, 30, now)!;
  assertEquals(s.dates.length, 35);
  assertEquals(weatherAsOf(s, tail.daily.time[36]).source, "unavailable");
  assert(weatherAsOf(s, s.today).tempMin > 0);
  // Доби немає, а години є — рахуємо з годин.
  const fromHours = openMeteo();
  blank(fromHours, 30, false);
  fromHours.hourly.precipitation[30 * 24 + 5] = 12;
  const h = buildSeries(fromHours, 30, now)!;
  assertEquals([h.tmax[30], h.tmin[30], h.precip[30]], [20, 20, 12]);
  // Один пропуск у минулому — як сусідній день; немає сьогодні або багатьох днів — погода недоступна.
  const gap = openMeteo();
  blank(gap, 10);
  assertEquals(buildSeries(gap, 30, now)!.tmin[10], 10);
  const today = openMeteo();
  blank(today, 30);
  assertEquals(buildSeries(today, 30, now), null);
  const many = openMeteo();
  for (const k of [3, 4, 5, 6]) blank(many, k);
  assertEquals(buildSeries(many, 30, now), null);
});
