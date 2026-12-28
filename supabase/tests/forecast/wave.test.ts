import { assertEquals } from "jsr:@std/assert@1.0.19";
import {
  calendarWave,
  detectWave,
  previousWave,
} from "../../functions/_shared/forecast/wave.ts";

Deno.test("calendarWave: травень → spring", () => {
  assertEquals(calendarWave(new Date("2026-05-15T12:00:00Z")), "spring");
});

Deno.test("calendarWave: серпень → summer2", () => {
  assertEquals(calendarWave(new Date("2026-08-15T12:00:00Z")), "summer2");
});

Deno.test("calendarWave: жовтень → autumn", () => {
  assertEquals(calendarWave(new Date("2026-10-15T12:00:00Z")), "autumn");
});

Deno.test("previousWave: autumn → summer2", () => {
  assertEquals(previousWave("autumn"), "summer2");
});

Deno.test("previousWave: spring → spring (кордон)", () => {
  assertEquals(previousWave("spring"), "spring");
});

Deno.test("detectWave: без GDD → календарна", () => {
  const w = detectWave(new Date("2026-09-11T12:00:00Z"), 50.45, 0);
  assertEquals(w, "autumn");
});

Deno.test("detectWave: кумулятивний GDD (CT-11) — нижче порогу spring → calendar, вище — хвиля за GDD", () => {
  // CT-11 (міграція 20260912000026) замінив ковзне вікно 8.7a на кумулятивний GDD з 1 січня.
  const d = new Date("2026-09-11T12:00:00Z");
  assertEquals(detectWave(d, 50.45, 0), "autumn");
  assertEquals(detectWave(d, 50.45, 100), "autumn"); // < spring:150 → calendar
  assertEquals(detectWave(d, 50.45, 9999), "late"); // ≥ late:2100
});

Deno.test("detectWave: GDD=100 (раніше → previousWave) теж autumn (8.7a)", () => {
  const w = detectWave(new Date("2026-09-11T12:00:00Z"), 50.45, 100);
  assertEquals(w, "autumn");
});

Deno.test("detectWave: latitude offset досі працює (8.7a)", () => {
  // lat 45 (південніше 50.45) → offset +14 днів: 25.09 + 14 = 09.10 → autumn
  const w = detectWave(new Date("2026-09-25T12:00:00Z"), 45, 50);
  assertEquals(w, "autumn");
});
