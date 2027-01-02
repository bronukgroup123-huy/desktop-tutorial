/// <reference lib="deno.window" />
// ============================================================================
// B0.8: справжні v1-обробники проти справжньої БД з усіма міграціями (локальний Supabase у CI).
//
// Навіщо: unit-тести підміняють БД (mock-db), тож розбіжності «код ↔ схема» їх не ловлять. Так сталося
// OPS-002 (2026-11-26): CHECK на ip_rate_limit.endpoint відхиляв нові назви, і кожен v1-запит у
// продакшені отримував 503. Тут кожен виклик іде через справжній обмежувач (RPC), RLS і SQL-функції.
//
// Запуск (див. .github/workflows/integration.yml):
//   API_URL=… ANON_KEY=… SERVICE_ROLE_KEY=… deno run --allow-net --allow-env --allow-read=openapi scripts/ci/integration/v1-smoke.ts
// Погода — синтетичний ряд у weather_cache, тож від Open-Meteo результат не залежить (рельєф ділянки сервер
// питає сам; немає відповіді — рахує без нього). Тривоги, Telegram і push не налаштовані й нічого не надсилають.
//
// Наприкінці звіряємося з openapi/v1.yaml: кожна операція викликана, має успішну відповідь (винятки — NO_SUCCESS),
// а кожен отриманий статус описано в специфікації. Нова операція без виклику тут — червоний CI.
// ============================================================================

const API = Deno.env.get("API_URL") ?? "http://127.0.0.1:54321";
const ANON = Deno.env.get("ANON_KEY") ?? Deno.env.get("PUBLISHABLE_KEY") ?? "";
const SERVICE = Deno.env.get("SERVICE_ROLE_KEY") ?? Deno.env.get("SECRET_KEY") ?? "";
if (!ANON || !SERVICE) throw new Error("ANON_KEY і SERVICE_ROLE_KEY потрібні (supabase status -o env)");

// Тест створює користувачів, точки й походи та видаляє акаунт — лише для локальної бази.
if (!["127.0.0.1", "localhost", "[::1]"].includes(new URL(API).hostname)) throw new Error("Лише локальний Supabase");

const failures: string[] = [];
let passed = 0;

// ─── Операції зі специфікації ───────────────────────────────────────────────
interface Operation { id: string; method: string; path: string; pattern: RegExp; responses: Set<string>; statuses: Set<number> }

/** Методи, шляхи й статуси з openapi/v1.yaml (відступи файлу сталі; розбіжність ловить звірка кількості). */
function parseOperations(yaml: string): Operation[] {
  const out: Operation[] = [];
  let path = "", method = "";
  for (const line of yaml.split("\n")) {
    if (/^\S/.test(line)) path = "";
    const p = line.match(/^ {2}(\/[^:]+):\s*$/);
    if (p) path = p[1];
    if (!path) continue;
    const m = line.match(/^ {4}(get|post|put|patch|delete):\s*$/);
    if (m) method = m[1].toUpperCase();
    const id = line.match(/^ {6}operationId: (\S+)/);
    if (id) {
      const pattern = new RegExp(`^${path.split("/").map((s) => (s.startsWith("{") ? "[^/]+" : s)).join("/")}$`);
      out.push({ id: id[1], method, path, pattern, responses: new Set(), statuses: new Set() });
    }
    const status = line.match(/^ {8}'(\d{3})':/);
    if (status) out.at(-1)?.responses.add(status[1]);
  }
  return out;
}

const spec = await Deno.readTextFile(new URL("../../../openapi/v1.yaml", import.meta.url));
const operations = parseOperations(spec);
const declared = (spec.match(/^\s+operationId:/gm) ?? []).length;
if (operations.length === 0 || operations.length !== declared || operations.some((o) => o.responses.size === 0)) {
  throw new Error(`openapi/v1.yaml: розібрано ${operations.length} з ${declared} операцій`);
}

/** Успіх недосяжний у цьому тесті — перевіряємо справжню відмову. */
const NO_SUCCESS = new Map([["claimCertificateReward", "сертифікат потребує всіх модулів, відкрито не всі"]]);

function record(method: string, path: string, status: number): void {
  const bare = `/${path.split("?")[0]}`;
  // Точний шлях важливіший за шаблон: /v1-picks/map — не /v1-picks/{id}.
  const found = operations.filter((o) => o.method === method && o.pattern.test(bare))
    .sort((a, b) => Number(a.path.includes("{")) - Number(b.path.includes("{")))[0];
  if (!found) {
    failures.push(`${method} ${bare}: такої операції немає в openapi/v1.yaml`);
    return;
  }
  found.statuses.add(status);
  if (!found.responses.has(String(status))) failures.push(`${found.id}: статус ${status} не описано в openapi/v1.yaml`);
}

async function json(res: Response): Promise<Record<string, unknown>> {
  const text = await res.text();
  try {
    return text ? JSON.parse(text) : {};
  } catch {
    return { raw: text.slice(0, 300) };
  }
}

/** Виклик функції; очікуваний статус — інакше записуємо збій (з тілом, щоб було видно причину). */
async function call(
  label: string,
  method: string,
  path: string,
  opts: { token?: string; body?: unknown; expect?: number[] } = {},
): Promise<Record<string, unknown>> {
  const headers: Record<string, string> = { apikey: ANON, "x-forwarded-for": "198.51.100.7" };
  if (opts.token) headers.Authorization = `Bearer ${opts.token}`;
  if (opts.body !== undefined) headers["Content-Type"] = "application/json";
  const res = await fetch(`${API}/functions/v1/${path}`, {
    method,
    headers,
    body: opts.body === undefined ? undefined : JSON.stringify(opts.body),
  });
  const body = await json(res);
  record(method, path, res.status);
  const expect = opts.expect ?? [200];
  if (expect.includes(res.status)) {
    passed++;
    console.log(`✓ ${label} — ${res.status}`);
  } else {
    failures.push(`${label}: ${method} ${path} → ${res.status} ${JSON.stringify(body).slice(0, 400)}`);
    console.log(`✗ ${label} — ${res.status} ${JSON.stringify(body).slice(0, 400)}`);
  }
  return (body.data ?? body) as Record<string, unknown>;
}

function check(label: string, ok: unknown, seen?: unknown): void {
  if (!ok) failures.push(`${label}: ${JSON.stringify(seen ?? null).slice(0, 300)}`);
}

/** Запис у базу напряму (службовий ключ) — лише для підготовки даних. */
async function seed(method: "POST" | "PATCH", path: string, body: unknown): Promise<void> {
  const res = await fetch(`${API}/rest/v1/${path}`, {
    method,
    headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json", Prefer: "resolution=merge-duplicates" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`seed ${path}: ${res.status} ${await res.text()}`);
  await res.body?.cancel();
}

async function auth(path: string, body: unknown, key = ANON): Promise<Record<string, unknown>> {
  const res = await fetch(`${API}/auth/v1/${path}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const data = await json(res);
  if (!res.ok) throw new Error(`auth ${path} → ${res.status} ${JSON.stringify(data)}`);
  return data;
}

// ─── Користувачі: гість (анонімний вхід, ADR-001) і зареєстрований ───────────
const guestLogin = await auth("signup", { data: {} });
const guest = guestLogin.access_token as string;
async function register(): Promise<{ id: string; token: string }> {
  const email = `ci-${crypto.randomUUID().slice(0, 8)}@example.test`;
  const password = `Ci-${crypto.randomUUID()}`;
  await auth("admin/users", { email, password, email_confirm: true }, SERVICE);
  const login = await auth("token?grant_type=password", { email, password });
  return { id: (login.user as { id: string }).id, token: login.access_token as string };
}
const { id: userId, token: user } = await register();
const { id: friendId, token: friend } = await register();
const guestId = (guestLogin.user as { id: string }).id;

// ─── Публічні ───────────────────────────────────────────────────────────────
await call("regions geometry (public)", "GET", "v1-regions/lvivska/geometry?detail=low");
await call("app-config (public)", "GET", "v1-app-config");

// ─── Онбординг: область і згода ──────────────────────────────────────────────
const me = await call("me", "GET", "v1-me", { token: user });
// Synthetic entitlement fixtures; never contact a store or RevenueCat.
check("me: new registered account is Free", me.is_pro === false && Array.isArray(me.features) && me.features.length === 0, me);
const billFree = await call("billing: no provider keys, no sales", "GET", "v1-billing", { token: user });
check("billing: defaults to Free", billFree.is_pro === false && billFree.sales_enabled === false && billFree.can_buy === false && billFree.billing_test_mode === false && billFree.billing_test_allowed === false, billFree);
const billChecking = await call("billing: registered sync without credentials", "POST", "v1-billing/sync", {
  token: user, body: { user_id: friendId, is_pro: true, valid_until: "2090-01-01" }, expect: [202]
});
check("billing: cannot grant from client body", billChecking.is_pro === false && billChecking.sync_status === "checking", billChecking);
const billGuest = await call("billing: guest may read offer", "GET", "v1-billing", { token: guest });
check("billing: guest cannot buy", billGuest.registered === false && billGuest.can_buy === false, billGuest);
await call("billing: guest sync denied", "POST", "v1-billing/sync", { token: guest, body: {}, expect: [403] });
await call("billing: no token denied", "GET", "v1-billing", { expect: [401] });

const validUntil = new Date(Date.now() + 60 * 60_000).toISOString();
const expiredAt = new Date(Date.now() - 60 * 60_000).toISOString();
await seed("POST", "entitlements", { user_id: userId, source: "support", state: "active", valid_until: validUntil, environment: "production" });
const proMe = await call("me: active Pro server fixture", "GET", "v1-me", { token: user });
check("me: Pro only exposes implemented server features", proMe.is_pro === true &&
  Array.isArray(proMe.features) && proMe.features.includes("analysis_pro") && proMe.features.includes("picks_pro_limit") && proMe.features.includes("badge_premium") && proMe.features.includes("compare_areas") && proMe.features.includes("weather_maps") && proMe.features.includes("gpx_tracks") && proMe.features.includes("map_all_ukraine") &&
  !proMe.features.includes("group_trips"), proMe);
const countryPath="v1-regions/geometry?all=true&level=low";
const country=await call("Ukraine overview active Pro","GET",countryPath,{token:user});
check("Ukraine overview only bounded administrative geometry",Array.isArray(country.regions)&&country.regions.length===27&&
  country.regions.every((r:Record<string,unknown>)=>Object.keys(r).every(k=>["id","slug","name","geometry"].includes(k)))&&
  new TextEncoder().encode(JSON.stringify({data:country})).length<=300000,
  {regions:(country.regions as unknown[])?.length});
await call("Ukraine overview Free denied","GET",countryPath,{token:friend,expect:[403]});
await call("Ukraine overview guest denied","GET",countryPath,{token:guest,expect:[403]});
await call("Ukraine overview missing JWT denied","GET",countryPath,{expect:[401]});
const billSupport = await call("billing: confirmed independent source", "GET", "v1-billing", {token:user});
check("billing: support grant not dependent on payment provider", billSupport.is_pro === true && billSupport.source === "support" && billSupport.sales_enabled === false, billSupport);

const otherMe = await call("me: second account has no inherited Pro", "GET", "v1-me", { token: friend });
check("me: Pro isolated by JWT", otherMe.is_pro === false, otherMe);
await seed("POST", "entitlements", { user_id: guestId, source: "support", state: "active", valid_until: validUntil, environment: "production" });
const guestMe = await call("me: guest remains Free", "GET", "v1-me", { token: guest });
check("me: guest cannot receive Pro", guestMe.is_pro === false, guestMe);
const proOverview = await call("analysis: server Pro sizes", "GET", "v1-analysis", { token: user });
check("analysis: Pro 10 km available", (proOverview.sizes as Array<Record<string,unknown>>).some((s) => s.size_km === 10 && s.available === true), proOverview);
await seed("POST", "entitlements", { user_id: userId, source: "support", state: "active", valid_until: expiredAt, environment: "production" });
const expiredMe = await call("me: expired Pro", "GET", "v1-me", { token: user });
check("me: DB time expires grant", expiredMe.is_pro === false, expiredMe);
await call("Ukraine overview expiry denied despite cached geometry","GET",countryPath,{token:user,expect:[403]});
const freeOverview = await call("analysis: expired Pro sizes", "GET", "v1-analysis", { token: user });
check("analysis: Free 10 km unavailable", (freeOverview.sizes as Array<Record<string,unknown>>).some((s) => s.size_km === 10 && s.available === false), freeOverview);
// The two-step private cap cannot be exceeded by concurrent writes at 4/14.
// Service RPC is used on the local DB to isolate the transactional invariant from photo transport.
const { id: capUserId } = await register();
async function capCreate(): Promise<Record<string, unknown>> {
  const res = await fetch(`${API}/rest/v1/rpc/create_pick`, {
    method: "POST",
    headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p_id: crypto.randomUUID(), p_user_id: capUserId, p_client_id: crypto.randomUUID(),
      p_lat: 50.4, p_lng: 30.5, p_photo_path: "picks/synthetic.jpg", p_visibility: "private" }),
  });
  const d = await json(res);
  if (!res.ok) throw new Error(`cap fixture: ${res.status} ${JSON.stringify(d)}`);
  return d;
}
const oldAt = new Date(Date.now() - 8 * 24 * 60 * 60_000).toISOString();
async function seedOldPick() {
  const d = await capCreate();
  if (d.created !== true) throw new Error("cap fixture create failed");
  const id = (d.pick as { id: string }).id;
  await seed("PATCH", `mushroom_picks?id=eq.${id}`, { created_at: oldAt });
}
for (let i = 0; i < 4; i++) await seedOldPick();
let race = await Promise.all([capCreate(), capCreate()]);
check("Free: concurrent private writes at 4 yield 1 success", race.filter((d) => d.created === true).length === 1 &&
  race.filter((d) => d.code === "private_limit_reached").length === 1, race);
await seed("PATCH", `mushroom_picks?user_id=eq.${capUserId}`, { created_at: oldAt });
await seed("POST", "entitlements", { user_id: capUserId, source: "support", state: "active", valid_until: validUntil, environment: "production" });
for (let i = 0; i < 9; i++) await seedOldPick();
race = await Promise.all([capCreate(), capCreate()]);
check("Pro: concurrent private writes at 14 yield 1 success", race.filter((d) => d.created === true).length === 1 &&
  race.filter((d) => d.code === "private_limit_reached").length === 1, race);
await seed("POST", "entitlements", { user_id: capUserId, source: "support", state: "active", valid_until: expiredAt, environment: "production" });
const deniedAfterExpiry = await capCreate();
check("Expired access denied inside the write", deniedAfterExpiry.code === "private_limit_reached", deniedAfterExpiry);
const terms = ((me.onboarding ?? {}) as Record<string, unknown>).terms_version;
await call("me: choose home region + accept terms", "PATCH", "v1-me", {
  token: user,
  body: { home_region_slug: "lvivska", ...(terms ? { accept_terms_version: terms } : {}) },
});

// Stage 4: real local DB and Edge Functions, no store or external payment.
await call("extra region: Free cannot select", "PATCH", "v1-me", {token:user,body:{extra_region_slug:"kyiv"},expect:[403]});
await seed("POST","entitlements",{user_id:userId,source:"support",state:"active",valid_until:validUntil,environment:"production"});
const second=await call("extra region: select once","PATCH","v1-me",{token:user,body:{extra_region_slug:"kyiv"}});
check("extra region: profile exposes authorized selection",second.extra_region_active===true && (second.extra_region as {slug?:string})?.slug==="kyiv",second);
const secondId=(second.extra_region as {id:number})?.id;
await call("extra region: own map","GET",`v1-picks/map?region_id=${secondId}`,{token:user});
await call("extra region: forest tiles","GET",`v1-forest-zones?region_id=${secondId}&limit=1`,{token:user});
await call("extra region: another selection refused","PATCH","v1-me",{token:user,body:{extra_region_slug:"odeska"},expect:[403]});
await call("Ukraine view does not authorize arbitrary region picks","GET","v1-picks/map?region_id=999999",{token:user,expect:[403]});
await call("Ukraine view does not authorize arbitrary region forest","GET","v1-forest-zones?region_id=999999&limit=1",{token:user,expect:[403]});
await call("Ukraine view does not authorize analysis outside selected regions","POST","v1-analysis",{token:user,body:{lat:46.48,lng:30.72,size_km:5},expect:[403]});
await seed("POST","entitlements",{user_id:userId,source:"support",state:"refunded",valid_until:validUntil,environment:"production"});
const retained=await call("extra region: expiry preserves choice","GET","v1-me",{token:user});
check("extra region: retained without entitlement",retained.extra_region_active===false && (retained.extra_region as {id:number})?.id===secondId,retained);
await call("extra region: map closed","GET",`v1-picks/map?region_id=${secondId}`,{token:user,expect:[403]});
await call("extra region: forest tiles closed","GET",`v1-forest-zones?region_id=${secondId}&limit=1`,{token:user,expect:[403]});

// ─── Тук-туки, друзі, аналіз, тести знань ───────────────────────────────────
await call("picks map", "GET", "v1-picks/map", { token: user });
await call("picks species", "GET", "v1-picks/species", { token: user });
await call("picks shared with me", "GET", "v1-picks/shared", { token: user });
// друзі потребують ніка (409 profile_required без нього) — задаємо нік і перевіряємо обидва випадки
await call("friends without a handle → profile_required", "GET", "v1-friends", { token: user, expect: [409] });
const handle = `гриб_${Math.floor(Math.random() * 1e6)}`;
await call("me: set handle", "PATCH", "v1-me", { token: user, body: { handle } });
await call("friends", "GET", "v1-friends", { token: user });
await call("analysis overview", "GET", "v1-analysis", { token: user });
await call("analysis feedback context", "GET", "v1-analysis/feedback?lat=49.84&lng=24.03", { token: user });
const quiz = await call("quiz overview", "GET", "v1-quiz", { token: user });
const modules = (quiz.modules ?? []) as Array<Record<string, unknown>>;
if (!modules.some((m) => m.id === "app" && m.status === "open")) {
  failures.push(`quiz: модуль app має бути відкритий, маємо ${JSON.stringify(modules.map((m) => [m.id, m.status]))}`);
}
const attempt = await call("quiz practice attempt", "POST", "v1-quiz/attempts", {
  token: user,
  body: { module_id: "app", practice: true },
});
const questions = (attempt.questions ?? []) as unknown[];
if (questions.length !== 15) failures.push(`quiz: у спробі ${questions.length} питань, очікувалось 15`);

// «Спори» й «Лавка» (B9.6a/b): екран, перегляд, покупка невідомого — 404, не 5xx
const spores = await call("me spores", "GET", "v1-me?spores=1", { token: user });
if (spores.balance !== 0 || !Array.isArray(spores.earn)) failures.push(`spores: ${JSON.stringify(spores).slice(0, 300)}`);
await call("shop", "GET", "v1-shop", { token: user });
await call("shop buy unknown → 404", "POST", "v1-shop", { token: user, body: { action: "buy", item_id: "no_such_item" }, expect: [404] });
await call("shop equip standard", "POST", "v1-shop", { token: user, body: { action: "equip", kind: "profile_bg", item_id: null } });

// ─── Профіль: нагороди й події ───────────────────────────────────────────────
await call("me rewards", "GET", "v1-me?rewards=1", { token: user });
await call("me rewards seen", "POST", "v1-me/rewards/seen", { token: user, body: { upto: 1 } });
await call("me milestone", "POST", "v1-me/milestone", { token: user, body: { event: "postcard" } });
await call("me cat gift", "POST", "v1-me/cat-gift", { token: user });
await call("me trophies", "GET", "v1-me?trophies=1", { token: user });
await call("me avatars", "GET", "v1-me?avatars=1", { token: user });

// ─── Тести знань: здати спробу, скарга на питання, нагорода без сертифіката ──
const submitted = await call("quiz submit", "POST", `v1-quiz/attempts/${attempt.attempt_id}/submit`, { token: user, body: { answers: {} } });
check("quiz submit: порожні відповіді — 0 правильних", submitted.correct === 0 && submitted.total === 15, submitted);
await call("quiz submit twice", "POST", `v1-quiz/attempts/${attempt.attempt_id}/submit`, { token: user, body: { answers: {} }, expect: [409] });
await call("quiz question report", "POST", `v1-quiz/questions/${(questions[0] as { id: string }).id}/report`, { token: user, body: { comment: "CI" } });
await call("certificate reward without a certificate", "POST", "v1-quiz/certificate/reward", { token: user, expect: [403, 409] });

// ─── Друзі ───────────────────────────────────────────────────────────────────
await call("friend: home region", "PATCH", "v1-me", {
  token: friend,
  body: { handle: `друг_${Math.floor(Math.random() * 1e6)}`, home_region_slug: "lvivska", ...(terms ? { accept_terms_version: terms } : {}) },
});
await call("friend request", "POST", "v1-friends", { token: user, body: { action: "request", user_id: friendId } });
await call("friend accept", "POST", "v1-friends", { token: friend, body: { action: "accept", user_id: userId } });
await call("friend profile", "GET", `v1-friends?user=${friendId}`, { token: user });
await call("friend invite", "GET", "v1-friends/invite", { token: user });
const device = `ci-device-${crypto.randomUUID()}`;
await call("social push on", "PUT", "v1-friends/push", { token: user, body: { token: device, platform: "android" } });
await call("social push off", "DELETE", "v1-friends/push", { token: user, body: { token: device } });

// ─── Ліси, тривоги ───────────────────────────────────────────────────────────
await call("forest zones", "GET", "v1-forest-zones?bbox=24.0,49.8,24.1,49.9&z=12", { token: user });
await call("air alerts (public)", "GET", "v1-air-alerts?region=lvivska");

// ─── Прогноз: ділянка від створення до видалення на синтетичній погоді ───────
const LAT = 49.84, LNG = 24.03;
const kyivDay = (offset: number) => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Kyiv" }).format(Date.now() + offset * 86_400_000);
const dates = Array.from({ length: 37 }, (_, i) => kyivDay(i - 30));
const each = <T>(v: T) => dates.map(() => v);
const pointWeather = {
  version: 3, dates, today: kyivDay(0), precip: each(4), tmax: each(18), tmin: each(9), tmean: each(13), humidity: each(85),
  soil: each(0.3), soilT: each(12), pressureStart: each(1012), pressureEnd: each(1013), fetchedAt: new Date().toISOString(),
};
await seed("POST", "weather_cache", {cell_key:"49.85:24.05",fetched_at:new Date().toISOString(),payload:pointWeather});
// B2.11 fixture: identical model values in neighbouring cells are legitimate.
await seed("POST","weather_cache", {cell_key:"grid:49.8400:24.0300:5",fetched_at:new Date().toISOString(),
  payload:{version:1,today:kyivDay(0),fetchedAt:new Date().toISOString(),points:Array.from({length:9},()=>({
    series:pointWeather,elevation:300,observedSoilT:each(true),observedPressure:each(true),
  }))}});
const area = await call("analysis: new area", "POST", "v1-analysis", { token: user, body: { lat: LAT, lng: LNG, size_km: 5 } });
const areaId = (area.area as { id?: string } | undefined)?.id;
check("analysis: ділянка й дні прогнозу", areaId && (area.days as unknown[] | undefined)?.length === 3, area);
await call("analysis: second area → limit", "POST", "v1-analysis", { token: user, body: { lat: LAT, lng: LNG, size_km: 5 }, expect: [409] });
await call("analysis: rename area", "PUT", `v1-analysis/areas/${areaId}`, { token: user, body: { label: "CI" } });
await call("analysis: refine forest", "PUT", `v1-analysis/areas/${areaId}/forest`, {
  token: user,
  body: { override: { types: [], extra: [{ species: "spruce", presence: "dominant" }] } },
});
await call("forecast for a point of the area", "POST", "v1-forecast", { token: user, body: { lat: LAT, lng: LNG, date: kyivDay(0) } });
await call("trip feedback", "POST", "v1-analysis/feedback", { token: user, body: { lat: LAT, lng: LNG, answer: "found" } });
await call("trip feedback twice", "POST", "v1-analysis/feedback", { token: user, body: { lat: LAT, lng: LNG, answer: "found" }, expect: [409] });
await call("wave push", "PUT", "v1-analysis/push", { token: user, body: { token: device, platform: "android", wave_alerts: true } });
// Щоденна розсилка про хвилі: людину перевірено раз; push у тесті вимкнено, тож нічого не надсилається.
async function waveAlerts(): Promise<Record<string, unknown>> {
  const res = await fetch(`${API}/functions/v1/v1-wave-alerts`, { method: "POST", headers: { apikey: ANON, "x-mr-server-key": SERVICE } });
  const body = await json(res);
  check("wave alerts", res.status === 200, [res.status, body]);
  return (body.data ?? {}) as Record<string, unknown>;
}
const wavesFirst = await waveAlerts(), wavesAgain = await waveAlerts();
check("wave alerts: one user, checked once", wavesFirst.users === 1 && wavesFirst.areas === 1 && wavesFirst.sent === 0 &&
  wavesFirst.remaining === 0 && wavesFirst.failed === 0 && wavesAgain.users === 0, [wavesFirst, wavesAgain]);
// Розклад бази: відповідь одразу, а людину перевірено вже після неї.
const waveDay = kyivDay(0);
await seed("PATCH", `wave_alert_progress?day=eq.${waveDay}`, { day: "2026-01-01" });
const waveTick = await fetch(`${API}/functions/v1/v1-wave-alerts`, {
  method: "POST", headers: { apikey: ANON, "x-mr-server-key": SERVICE, "x-mr-background": "1" },
});
const waveStarted = await json(waveTick);
check("wave alerts: background start", waveTick.status === 202 && (waveStarted.data as { started?: boolean } | undefined)?.started === true, [waveTick.status, waveStarted]);
let waveChecked: unknown = null;
for (let i = 0; i < 30; i++) {
  const res = await fetch(`${API}/rest/v1/wave_alert_progress?select=day,done`, { headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}` } });
  waveChecked = await res.json();
  if ((waveChecked as Array<{ day?: string; done?: boolean }>)[0]?.done && (waveChecked as Array<{ day?: string }>)[0]?.day === waveDay) break;
  await new Promise((resolve) => setTimeout(resolve, 1000));
}
check("wave alerts: background work finished", JSON.stringify(waveChecked) === JSON.stringify([{ day: waveDay, done: true }]), waveChecked);

// Завдання розкладу — з тим самим тілом і заголовками, що в міграції 20270101140000.
const scheduled = { method: "POST", headers: { apikey: ANON, "Content-Type": "application/json", "x-mr-server-key": SERVICE, "x-mr-background": "1" }, body: "{}" };
// Прибирання фото за розкладом: відповідь одразу, звіт (лише перегляд, без видалення) — після неї.
const cleanupTick = await fetch(`${API}/functions/v1/v1-photo-cleanup`, scheduled);
check("photo cleanup: background start", cleanupTick.status === 202, [cleanupTick.status, await json(cleanupTick)]);
let cleanupRuns: unknown = null;
for (let i = 0; i < 30; i++) {
  const res = await fetch(`${API}/rest/v1/photo_cleanup_runs?select=mode,deleted_objects,truncated,resumed,stopped_by&stopped_by=not.is.null`, { headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}` } });
  cleanupRuns = await res.json();
  if (Array.isArray(cleanupRuns) && cleanupRuns.length > 0) break;
  await new Promise((resolve) => setTimeout(resolve, 1000));
}
check("photo cleanup: background report", JSON.stringify(cleanupRuns) === JSON.stringify([{ mode: "dry_run", deleted_objects: 0, truncated: false, resumed: false, stopped_by: "end" }]), cleanupRuns);
// Звірка оплат без налаштованого магазину: одразу відповідає, що працювати нема з чим.
const syncTick = await fetch(`${API}/functions/v1/v1-billing-reconcile`, scheduled);
const syncAnswer = await json(syncTick);
check("billing sync: not configured", syncTick.status === 200 && (syncAnswer.data as { configured?: boolean } | undefined)?.configured === false, [syncTick.status, syncAnswer]);

// Comparison: one debit per selected slot, replay-safe and transactionally capped.
const {id:compareUserId,token:compareUser}=await register();
await call("compare account home region","PATCH","v1-me",{token:compareUser,body:{home_region_slug:"lvivska",...(terms ? {accept_terms_version:terms}:{})}});
await call("compare: Free denied", "POST", "v1-analysis/compare", {token:compareUser,body:{area_ids:[areaId,crypto.randomUUID()],date:kyivDay(0)},expect:[403]});
await seed("POST","entitlements",{user_id:compareUserId,source:"support",state:"active",valid_until:validUntil,environment:"production"});
const compareFirst = await call("analysis: Pro first compare area","POST","v1-analysis",{token:compareUser,body:{lat:LAT,lng:LNG,size_km:5}});
const firstId=(compareFirst.area as {id:string}).id;
const compareSecond = await call("analysis: Pro second area","POST","v1-analysis",{token:compareUser,body:{lat:LAT,lng:LNG,size_km:5}});
const compareSecondId = (compareSecond.area as {id:string}).id;
const weatherPath=`v1-analysis/areas/${firstId}/extended-weather`;
const weather=await call("weather maps: active Pro cached grid","GET",weatherPath,{token:compareUser});
check("weather maps: 30-day history and 3x3 cells",weather.grid_size===3 &&
  Array.isArray(weather.history)&&weather.history.length===30 &&
  Array.isArray(weather.layers)&&weather.layers.length===3&&weather.layers.every((l:Record<string,unknown>)=>
    ((l.geojson as {features:unknown[]}).features??[]).length===9),weather);
await call("weather maps: unrelated Free denied","GET",weatherPath,{token:friend,expect:[403]});
await call("weather maps: guest denied","GET",weatherPath,{token:guest,expect:[403]});
await call("weather maps: missing area denied","GET",`v1-analysis/areas/${crypto.randomUUID()}/extended-weather`,{token:compareUser,expect:[404]});
const compareBody={area_ids:[firstId,compareSecondId],date:kyivDay(0),request_id:crypto.randomUUID()};
const beforeCompare=await call("compare: quota before","GET","v1-analysis",{token:compareUser});
const comparison=await call("compare: rank two areas","POST","v1-analysis/compare",{token:compareUser,body:compareBody});
const replay=await call("compare: same request no double debit","POST","v1-analysis/compare",{token:compareUser,body:compareBody});
check("compare: no numeric score and same replay",Array.isArray(comparison.ranking) &&
  comparison.ranking.length===2 && comparison.ranking.every((r:Record<string,unknown>)=>!("score" in r)) &&
  JSON.stringify(comparison)===JSON.stringify(replay),comparison);
const afterCompare=await call("compare: quota after","GET","v1-analysis",{token:compareUser});
type CompareArea={id:string; usage:{used:number}};
const oldAreas=beforeCompare.areas as CompareArea[];
check("compare: each area exactly one debit",(afterCompare.areas as CompareArea[]).every(a=>a.usage.used===oldAreas.find(b=>b.id===a.id)!.usage.used+1),afterCompare);
await call("compare: foreign or missing area","POST","v1-analysis/compare",{token:compareUser,body:{area_ids:[firstId,crypto.randomUUID()],date:kyivDay(0)},expect:[404]});
for (const slot of [1,2]) await seed("PATCH",`analysis_usage?user_id=eq.${compareUserId}&slot=eq.${slot}&day=eq.${kyivDay(0)}`,{count:9});
const compareRpc=async(name:string,body:Record<string,unknown>)=> {
  const r=await fetch(`${API}/rest/v1/rpc/${name}`,{method:"POST",headers:{apikey:SERVICE,Authorization:`Bearer ${SERVICE}`,"Content-Type":"application/json"},body:JSON.stringify(body)});
  return {status:r.status,data:await json(r)};
};
const concurrent=await Promise.all([crypto.randomUUID(),crypto.randomUUID()].map(async id=>({id,...await compareRpc("reserve_area_compare",{p_user_id:compareUserId,p_request_id:id,p_area_ids:compareBody.area_ids,p_date:compareBody.date})})));
check("compare: concurrent last quota exactly once",concurrent.filter(a=>a.status===200).length===1 && concurrent.filter(a=>a.data.message==="analysis_limit_reached").length===1,concurrent.map(a=>a.status));
for (const a of concurrent.filter(a=>a.status===200)) await compareRpc("abort_area_compare",{p_user_id:compareUserId,p_request_id:a.id,p_lease:a.data.lease});
await call("analysis: delete Pro first compare area","DELETE",`v1-analysis/areas/${firstId}`,{token:compareUser});
await call("analysis: delete Pro second area","DELETE",`v1-analysis/areas/${compareSecondId}`,{token:compareUser});
await seed("POST","entitlements",{user_id:compareUserId,source:"support",state:"active",valid_until:expiredAt,environment:"production"});
await call("weather maps: expired access denied","GET",weatherPath,{token:compareUser,expect:[403]});
await call("compare: expired cannot replay","POST","v1-analysis/compare",{token:compareUser,body:compareBody,expect:[403]});
await call("analysis: delete a foreign area", "DELETE", `v1-analysis/areas/${areaId}`, { token: friend, expect: [404] });
await call("analysis: delete area", "DELETE", `v1-analysis/areas/${areaId}`, { token: user });

// ─── Знахідка: завантажити фото → створити → поділитися → прибрати доступ → видалити ─
const jpeg = Uint8Array.from(atob(
  "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABsSFBcUERsXFhceHBsgKEIrKCUlKFE6PTBCYFVlZF9VXVtqeJmBanGQc1tdhbWGkJ6jq62rZ4C8ybqmx5moq6T/2wBDARweHigjKE4rK06kbl1upKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKT/wAARCAAQABADASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAT/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFAEBAAAAAAAAAAAAAAAAAAAAA//EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AJgAlf/Z",
), (c) => c.charCodeAt(0));
async function createPick(token: string, body: Record<string, unknown>, expect: number[]): Promise<Record<string, unknown>> {
  const clientId = crypto.randomUUID();
  const upload = await call("pick upload url", "POST", "v1-picks/upload-url", {
    token,
    body: { client_id: clientId, content_type: "image/jpeg", size_bytes: jpeg.length },
  });
  // У CI функції знають Supabase за внутрішньою адресою (kong:8000), тест — за зовнішньою: шлях і підпис ті самі.
  const signed = new URL(String(upload.upload_url));
  const put = await fetch(`${API}${signed.pathname}${signed.search}`, { method: "PUT", headers: { "Content-Type": "image/jpeg" }, body: jpeg });
  const text = await put.text();
  if (!put.ok) throw new Error(`photo upload: ${put.status} ${text.slice(0, 300)}`);
  const pickBody = { client_id: clientId, path: upload.path, lat: LAT, lng: LNG, captured_at: new Date().toISOString(), ...body };
  const pick = await call("pick create", "POST", "v1-picks", { token, body: pickBody, expect });
  const again = await call("pick create: retry → the same pick", "POST", "v1-picks", { token, body: pickBody });
  check("pick retry: та сама точка", again.id === pick.id && pick.id, [pick, again]);
  return pick;
}
const minePick = (await createPick(user, { visibility: "private", species_id: "boletus_edulis", retain_local_photo: true }, [201])).id;
const thumbnailCard = await call("pick: own preview only", "GET", `v1-picks/${minePick}`, { token: user });
check("pick preview flag", thumbnailCard.photo_thumbnail_only === true, thumbnailCard.photo_thumbnail_only);
const thumbnailUrl = new URL(String(thumbnailCard.photo_url));
const thumbnailResponse = await fetch(`${API}${thumbnailUrl.pathname}${thumbnailUrl.search}`);
const thumbnailBytes = new Uint8Array(await thumbnailResponse.arrayBuffer());
check("private photo is a bounded JPEG", thumbnailResponse.ok && thumbnailBytes.length <= 30*1024 &&
  thumbnailBytes[0] === 0xff && thumbnailBytes[1] === 0xd8 && thumbnailBytes[2] === 0xff,
  { status: thumbnailResponse.status, bytes: thumbnailBytes.length });
await call("pick: share with a friend", "POST", `v1-picks/${minePick}/shares`, { token: user, body: { friend_ids: [friendId] } });
const shared = await call("pick: friend sees it", "GET", "v1-picks/shared", { token: friend });
check("pick: друг бачить точку", (shared.picks as Array<{ id: string }> | undefined)?.some((p) => p.id === minePick), shared);
await call("pick: revoke one friend", "DELETE", `v1-picks/${minePick}/shares/${friendId}`, { token: user });
await call("pick: revoke everyone", "DELETE", `v1-picks/${minePick}/shares`, { token: user });
await call("pick: friend no longer opens it", "GET", `v1-picks/${minePick}`, { token: friend, expect: [404] });
await call("pick: edit description", "PATCH", `v1-picks/${minePick}`, { token: user, body: { description: "CI" } });
await call("pick: friend cannot delete it", "DELETE", `v1-picks/${minePick}`, { token: friend, expect: [404] });
await call("pick: delete", "DELETE", `v1-picks/${minePick}`, { token: user });
await call("pick: deleted → 404", "GET", `v1-picks/${minePick}`, { token: user, expect: [404] });
const deletedOwn = await call("picks: which of mine are deleted", "POST", "v1-picks/deleted", { token: user, body: { ids: [minePick, crypto.randomUUID()] } });
check("deleted: own pick only", JSON.stringify(deletedOwn.deleted) === JSON.stringify([minePick]), deletedOwn);
const deletedForeign = await call("picks: another user's deleted pick", "POST", "v1-picks/deleted", { token: friend, body: { ids: [minePick] } });
check("deleted: nothing about another user", JSON.stringify(deletedForeign.deleted) === "[]", deletedForeign);

// Публічна точка у вузькій смузі лісу (на схід від точки): мітка — в її межах, за 300–500 м (ADR-019 §19.6).
await seed("PATCH", `users?id=eq.${userId}`, { rating: 500 });
const publicPick = (await createPick(user, {
  visibility: "public",
  species_id: "boletus_edulis",
  ai_check: { model_version: "ci", subject: "mushroom", top: [{ species_id: "boletus_edulis", level: "high" }], match: true, twin_alert: false },
  forest_contour: [[[LNG - 0.0005, LAT - 0.0005], [LNG + 0.009, LAT - 0.0005], [LNG + 0.009, LAT + 0.0005], [LNG - 0.0005, LAT + 0.0005]]],
}, [201])).id;
const shifts = await compareRpc("pick_neighbour_displays", { p_user_id: userId, p_lat: LAT, p_lng: LNG, p_pick_id: publicPick });
const shown = (shifts.data as unknown as Array<Record<string, number>>)[0];
check("public pick: label stays in the forest", shown && Math.abs(shown.label_lat - LAT) <= 0.00051 && shown.label_lng > LNG + 0.003 &&
  shown.shift_m >= 300 && shown.shift_m <= 500, shifts);

// Дві знахідки поруч, опубліковані одночасно, — по різні боки межі клітинки зсуву: без звірки мали б два різні зсуви.
{
  const { id: authorId, token: author } = await register();
  await call("race author home region", "PATCH", "v1-me", { token: author, body: { home_region_slug: "lvivska", ...(terms ? { accept_terms_version: terms } : {}) } });
  await seed("PATCH", `users?id=eq.${authorId}`, { rating: 500 });
  const edge = Math.round(LAT * 100) / 100;
  // Тісне місце поза контуром лісу: тут спільний зсув завжди можливий (винятки для лісу й малого гаю — ADR-019 §19.6).
  const ai = { model_version: "ci", subject: "mushroom", top: [{ species_id: "boletus_edulis", level: "high" }], match: true, twin_alert: false };
  const both = await Promise.all([edge - 0.0002, edge + 0.0002].map((lat) =>
    createPick(author, { lat, visibility: "public", species_id: "boletus_edulis", ai_check: ai }, [201])));
  const known = await compareRpc("pick_neighbour_displays", { p_user_id: authorId, p_lat: edge, p_lng: LNG });
  check("public picks at the same moment share one shift", both.every((p) => p.visibility === "public") && (known.data as unknown as unknown[]).length === 1, known);

  // Те саме для «нова + публікація приватної» й двох публікацій приватних: інші автори, те саме місце.
  for (const kinds of ["create+update", "update+update"]) {
    const { id, token } = await register();
    await call("race author home region", "PATCH", "v1-me", { token, body: { home_region_slug: "lvivska", ...(terms ? { accept_terms_version: terms } : {}) } });
    await seed("PATCH", `users?id=eq.${id}`, { rating: 500 });
    const hidden = (lat: number) => createPick(token, { lat, visibility: "private", species_id: "boletus_edulis" }, [201]);
    const publish = (pick: Record<string, unknown>) =>
      call("publish a private pick", "PATCH", `v1-picks/${pick.id}`, { token, body: { visibility: "public", ai_check: ai } });
    const second = await hidden(edge + 0.0002);
    const first = kinds === "update+update" ? await hidden(edge - 0.0002) : null;
    await Promise.all([
      first ? publish(first) : createPick(token, { lat: edge - 0.0002, visibility: "public", species_id: "boletus_edulis", ai_check: ai }, [201]),
      publish(second),
    ]);
    const shifts = await compareRpc("pick_neighbour_displays", { p_user_id: id, p_lat: edge, p_lng: LNG });
    check(`public picks at the same moment share one shift: ${kinds}`, (shifts.data as unknown as unknown[]).length === 1, shifts);

    // Функція попередньої версії викликає RPC без нового параметра: під час оновлення це має працювати.
    const old = await compareRpc("update_pick_guarded", { p_user_id: id, p_pick_id: second.id, p_visibility: "private", p_set_description: false,
      p_description: null, p_display_lat: null, p_display_lng: null, p_ai_check: null });
    check(`previous function version keeps working: ${kinds}`, old.status === 200 && old.data.ok === true, old);
  }
}

// AUD-001. Синтетичний похід без одержувачів чи зовнішніх сповіщень.
{
  const id = crypto.randomUUID();
  await seed("POST", "hikes", {
    id, owner_id: userId, route: [{ lat: 0, lng: 0, label: "CI" }], expected_return: new Date(Date.now() + 3600000).toISOString(),
  });
  await call("guardian overview", "GET", "v1-guardian", { token: user });

  // Скарга на фото й перевірка фото перед публікацією: справжні SQL-функції, точки — без файлів у Storage.
  const pick = async (owner: string, visibility: string) => {
    const pickId = crypto.randomUUID();
    await seed("POST", "mushroom_picks", {
      id: pickId, user_id: owner, geom: "SRID=4326;POINT(24.03 49.84)", photo_url: `picks/${pickId}.jpg`,
      display_geom: visibility === "public" ? "SRID=4326;POINT(24.03 49.84)" : null,
      mushroom_type: "boletus_edulis", species_id: "boletus_edulis", pick_type: visibility,
    });
    return pickId;
  };
  const foreignPick = await pick(guestId, "public");
  const reportPath = `v1-picks/${foreignPick}/photo-report`;
  await call("photo report: guest", "POST", reportPath, { token: guest, body: { reason: "person" }, expect: [403] });
  await call("photo report: unknown reason", "POST", reportPath, { token: user, body: { reason: "x" }, expect: [422] });
  await call("photo report", "POST", reportPath, { token: user, body: { reason: "not_mushroom" } });
  const reported = await call("card after a photo report", "GET", `v1-picks/${foreignPick}`, { token: user });
  if (!reported.photo_reported_label || (reported.actions as string[]).includes("report_photo")) {
    failures.push(`photo report: ${JSON.stringify(reported).slice(0, 300)}`);
  }
  const ownPick = await pick(userId, "private");
  await call("publish an unchecked photo", "PATCH", `v1-picks/${ownPick}`, { token: user, body: { visibility: "public" }, expect: [422] });

  // Real live upload/close; no external recipients. Track archive is independent of payment.
  const trackAt = new Date().toISOString();
  await call("guardian live track Free", "POST", "v1-guardian",{token:user,body:{action:"track",hike_id:id,
    points:[{lat:50.4,lng:28.6,t:trackAt,acc:8},{lat:50.41,lng:28.61,t:new Date(Date.parse(trackAt)+1000).toISOString(),acc:300}],battery:90}});
  const action = (label: string, action: string, expect = [200]) =>
    call(label, "POST", "v1-guardian", { token: user, body: { action, hike_id: id, sos_revision: 0 }, expect });
  const results = await Promise.all([action("SOS A", "sos"), action("SOS B", "sos")]);
  const hikes = results.map((r) => r.hike as Record<string, unknown> | undefined);
  if (!hikes.every((h) => h?.id === id && h.status === "sos" && h.sos_dispatch === "no_guardians" &&
    h.sos_revision === 0 && typeof h.sos_at === "string" && h.sos_at === hikes[0]?.sos_at)) {
    failures.push("guardian: concurrent SOS must resolve to one alarm without recipients");
  }
  const cancelled = (await action("cancel SOS", "sos_cancel")).hike as Record<string, unknown> | undefined;
  if (cancelled?.status !== "active" || cancelled.sos_revision !== 1 || cancelled.sos_at !== null) {
    failures.push("guardian: cancellation must advance the revision");
  }
  const stale = await action("stale SOS", "sos", [409]);
  if (stale.error !== "sos_changed") failures.push("guardian: expected sos_changed");
  await action("finish test hike", "finish");
  const gpxPath=`v1-guardian/archive/${id}/gpx`;
  await call("archive Free denied","GET","v1-guardian/archive",{token:user,expect:[403]});
  await call("GPX Free denied","GET",gpxPath,{token:user,expect:[403]});
  await call("archive guest denied","GET","v1-guardian/archive",{token:guest,expect:[403]});
  await seed("POST","entitlements",{user_id:userId,source:"support",state:"active",valid_until:validUntil,environment:"production"});
  const archive=await call("archive active Pro own","GET","v1-guardian/archive",{token:user});
  check("archive lists only closed owner summary",Array.isArray(archive.items)&&archive.items.some((a:Record<string,unknown>)=>a.id===id&&a.has_track===true),archive);
  const gpx=await call("GPX active Pro own","GET",gpxPath,{token:user});
  check("GPX 1.1 actual good fix only",gpx.point_count===1&&gpx.omitted_points===1&&typeof gpx.gpx==="string"&&gpx.gpx.includes('version="1.1"')&&!gpx.gpx.includes('50.410000'),{point_count:gpx.point_count,omitted_points:gpx.omitted_points});
  const closedDetail=await call("legacy closed detail has no live track","GET",`v1-guardian?hike=${id}`,{token:user});
  check("legacy closed route never returns archived GPS",((closedDetail.hike as {track:unknown[]}).track??[]).length===0);
  await seed("POST","entitlements",{user_id:compareUserId,source:"support",state:"active",valid_until:validUntil,environment:"production"});
  await call("GPX foreign Pro denied","GET",gpxPath,{token:compareUser,expect:[404]});
  await seed("POST","entitlements",{user_id:compareUserId,source:"support",state:"active",valid_until:expiredAt,environment:"production"});
  await seed("POST","entitlements",{user_id:userId,source:"support",state:"refunded",valid_until:validUntil,environment:"production"});
  await call("GPX refunded denied","GET",gpxPath,{token:user,expect:[403]});

}

// ─── Гість: дозволене працює, заборонене — 403, а не 5xx ─────────────────────
await call("guest shop", "GET", "v1-shop", { token: guest });
await call("guest shop buy → registration_required", "POST", "v1-shop", { token: guest, body: { action: "buy", item_id: "marker_red" }, expect: [403] });
await call("guest spores → registration_required", "GET", "v1-me?spores=1", { token: guest, expect: [403] });
await call("guest me", "GET", "v1-me", { token: guest });
await call("guest quiz overview", "GET", "v1-quiz", { token: guest });
await call("guest friends → registration_required", "GET", "v1-friends", { token: guest, expect: [403] });

// ─── Без токена — 401 (і не 5xx) ─────────────────────────────────────────────
await call("me without token → 401", "GET", "v1-me", { expect: [401] });

// ─── Видалення акаунта — останнє: токен ще дійсний, але профілю вже немає ────
await call("delete the account", "DELETE", "v1-me", { token: friend });
await call("deleted account → 404", "GET", "v1-me", { token: friend, expect: [401, 404] });

// ─── Повнота: кожну операцію зі специфікації справді викликано ───────────────
for (const o of operations) {
  if (o.statuses.size === 0) failures.push(`${o.id}: операцію ${o.method} ${o.path} не викликано — додайте її в цей тест`);
  else if (![...o.statuses].some((x) => x >= 200 && x < 300) && !NO_SUCCESS.has(o.id)) {
    failures.push(`${o.id}: жодної успішної відповіді (${[...o.statuses].join(", ")})`);
  }
}
for (const id of NO_SUCCESS.keys()) {
  if (!operations.some((o) => o.id === id)) failures.push(`NO_SUCCESS: операції ${id} немає в openapi/v1.yaml`);
}
console.log(`\nОперацій зі специфікації викликано: ${operations.filter((o) => o.statuses.size > 0).length} з ${operations.length}`);

console.log(`\n${passed} перевірок пройшло, ${failures.length} — ні`);
if (failures.length) {
  console.error("\nЗбої:\n" + failures.map((f) => `- ${f}`).join("\n"));
  Deno.exit(1);
}
