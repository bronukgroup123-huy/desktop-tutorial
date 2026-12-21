# Prioritized engineering backlog

Statuses: ready · in_progress · in_review (PR open) · done (merged) · blocked_* · paused · blocked_rate_limit.
Order inside a priority is the recommended execution order. Work is manual/interactive: an agent starts
only after an owner message, uses a dedicated branch and PR, and never merges its own work.
Agent state (this directory) is updated in its own small PR after the task PR, not inside it — two task
PRs appending to PROGRESS.md conflicted (#129).

**Default ownership confirmed by the owner on 2026-11-24 (boundary source: PR #116):**
- **Codex:** security, backend hardening, CI, operations and release infrastructure (`SEC-*`, `OPS-*`,
  `CI-*`, `AND-*`, `IOS-*`, `QA-002/003`).
- **Claude:** Flutter UI/UX, accessibility, performance, product features (including their migrations),
  web cleanup and product documentation (`UI-*`, `PERF-*`, `PROD-*`, `WEB-*`, `DOC-*`).

Do not take an item from the other zone without a direct owner instruction. PR #116 contains the original
split but also stale task statuses; use it to review boundaries, not as a merge-ready state update.

## Security program summary — 2026-12-16

| Metric | Current state |
|---|---|
| Formal tracked security tasks | 15 (`SEC-001`–`SEC-015`) |
| Implemented and merged | 15 |
| Open numbered security implementation | 0 |
| Clear implementation attribution | Codex 11 · Claude 3 · historical/shared 1 (`SEC-001`) |
| Residual verification | staging checks for `SEC-001`–`SEC-004` (BLK-007); first scheduled run after the `SEC-015` merge |
| Next audit candidate | branch-triggered Android test APK secret/configuration boundary (not yet a confirmed finding) |

The counter records confirmed findings/remediations, not a claim that security review is permanently complete.
Create a new `SEC-*` item only after a concrete defect is reproduced or a trust-boundary gap is confirmed.

## P0 — security and correctness

### SEC-001 — protect internal Guardian jobs
- Status: done — PR #108 (merged 2026-11-22). Residual: staging 401 checks (no staging project, BLK-007).

### SEC-002 — SECURITY DEFINER functions unreachable by API roles
- Goal: anon/authenticated cannot execute any SECURITY DEFINER function in public; fixed search_path.
- Scope: migration 20261122100000, SQL regression security_definer_privileges.sql, local DB harness.
- Acceptance: 62 migrations apply; all SQL tests pass; the new test fails without the migration.
- Status: done — PR #109 (merged 2026-11-22).
- Residual: staging verification remains blocked by BLK-007.

### SEC-005 — retire legacy Guardian v0, demo and weather-proxy endpoints
- Goal: remove deployed surface that ADR-022 replaced and no client uses (AUD-SEC-005, AUD-SEC-006).
- Scope: deploy.yml (stop deploying, add to deletion loop: 14 guardian-* v0 owner endpoints, guardian-tick,
  guardian-notify, guardian-retry, guardian-demo-create, forecast-weather); migration unscheduling legacy
  cron jobs and the notify trigger; delete function sources and their tests; smoke-test.yml update.
  Keep legacy data tables (deletion/retention is an owner decision → note in BLOCKERS).
- Acceptance: fresh-DB migrations + SQL tests pass; Deno tests pass; deno check of all remaining entrypoints
  loses the legacy errors; no client reference to removed functions; smoke test no longer calls them.
- Tests: SQL assertion that the legacy cron jobs are absent; Deno suite; grep guard in CI optional.
- Status: done — PR #111 (merged 2026-11-22). Also retired the legacy `forecast` function
  (unused, public compute) and closed QA-002 in the same PR.
- Residual: legacy data retention is still an owner decision (BLK-009).

### SEC-003 — rate limiting must not fail open
- Goal: abuse protection survives RPC/database failures.
- Scope: supabase/functions/_shared/rate-limit.ts (legacy IP limiter) and v1 enforceRateLimit; tests.
- Acceptance: mutating/notification endpoints fail closed (503) when the limiter cannot decide; public reads
  follow a documented policy; no non-atomic fallback counter.
- Tests: RPC failure, storage failure, 429, concurrency where possible.
- Status: done — PR #112 (merged 2026-11-22).
- Residual: deployed 503 behavior remains unverified without staging (BLK-007).

### SEC-004 — Edge Function authentication matrix and default JWT verification
- Goal: every deployed function classified (public / user JWT / service role / webhook secret) and platform
  JWT verification enabled by default, with an explicit allowlist of public endpoints.
- Scope: supabase/config.toml per-function verify_jwt (or deploy flags), docs/agent/SECURITY_REPORT.md matrix,
  negative tests for missing/invalid/anonymous tokens.
- Depends on: SEC-005 (fewer functions to classify).
- Status: done — PR #113 (merged 2026-11-22).
- Residual: deployed gateway smoke remains blocked without staging (BLK-007).

### SEC-006 — private data and IDOR/BOLA negative tests
- Goal: prove that precise coordinates, private picks, hike tracks, friends and Guardian data never leak to
  other users through v1 endpoints or RLS.
- Scope: Deno handler tests with foreign IDs; SQL RLS tests for picks/hikes/friendships/trophies; storage
  object paths of private photos.
- Status: done — PR #114 (merged 2026-11-22). The existing endpoint and SQL suites cover foreign precise
  coordinates, private picks, hike/Guardian tracks, friendships and trophies; the PR added direct private
  photo storage RLS coverage.

### SEC-007 — serialize rating ledger updates (owner: Codex)
- Goal: keep `users.rating` equal to the `rating_events` sum when independent server sources award points
  concurrently.
- Evidence: the two-transaction regression added in commit `d3be70d` fails on the PROD-001 trigger even
  though both ledger rows commit; the last stale `UPDATE users` loses one point.
- Status: done — PR #130 merged 2026-11-25. Migration `20261125191233` locks the user's row before
  recomputing the sum; merge tests, Security and Supabase deployment passed on `13aa529`.

### SEC-008 — migrations do not enable RLS on four service tables (owner: Codex)
- Evidence (DOC-001, fresh local DB from all 65 migrations, 2026-11-25): RLS is enabled on 38 of 42 public
  tables. `forest_polygons`, `guardian_tick_log`, `user_push_tokens`, `guardian_push_tokens` only get
  `FORCE ROW LEVEL SECURITY` (20260912000017), never `ENABLE`; production presumably has it from the 2026-09
  Dashboard setup, so migrations and production may differ.
- Current exposure: none found — `anon` and `authenticated` have no SELECT/INSERT on them (REVOKE in the same
  migration). This is defense in depth and migration/production parity.
- Suggested scope: migration enabling RLS on the four tables (or dropping the retired Guardian v0 ones after
  BLK-009), SQL regression «every public table has relrowsecurity».
- Status: done — PR #181 merged 2026-11-28 (taken by Claude 2026-11-27 after ~48 h untouched)
  (BACKLOG rule for the other agent's items); migration 20261128160000 + SQL test rls_every_public_table.sql.

### SEC-009 — production dependency vulnerability (owner: Codex)
- Goal: remove the critical `@xmldom/xmldom` advisory inherited through `osmtogeojson` without replacing it with
  the obsolete unscoped parser package.
- Status: done — PR #201 merged 2026-12-04 as `37210c3`; the compatible parser override, JSON/XML conversion
  regressions and blocking production dependency audit are in `main`.

### SEC-010 — redact Storage cleanup failures (owner: Codex)
- Goal: keep draft photo paths (user/client UUIDs) and provider error payloads out of application logs.
- Status: done — PR #268 merged 2026-12-13 as `0b29597`; the cleanup path now emits only a static event and a
  regression test proves path/user identifiers cannot reach the log.

### SEC-011 — isolate autonomy workflow credentials (owner: Codex)
- Goal: ensure generated/AI-controlled commands never receive repository write credentials, and the publisher never
  receives the OpenAI key or executes generated code.
- Scope: read-only maintenance job with non-persisted checkout; binary patch artifact; separate scoped publisher;
  patch secret scan before push; policy and mutation tests for the trust boundary.
- Status: done — PR #270 merged as `c3d13b4` on 2026-12-13. Final pre-merge CI, Android test APK and post-merge
  Tests/Security/real-handler integration passed. `CODEX_AUTONOMY_ENABLED` remains unchanged and disabled by owner
  policy (AUT-001 / BLK-005); the workflow was not dispatched.

### SEC-012 — isolate branch workflow credentials from generated code (owner: Codex)
- Goal: prevent model/photo generation code from sharing the repository write credential used to publish its result.
- Scope: read-only AI build and Twin Photos fetch jobs with non-persisted checkout credentials; short-lived model or
  binary-patch artifacts; distinct write-scoped publishers; AI release publication only from `main`; Gitleaks scan
  before a generated photo patch can be committed; fail-closed policy and mutation tests for those boundaries.
- Status: done — PR #282 merged as `a7545ae` on 2026-12-14. Hosted PR checks passed (15 successful, 3 expected
  skips, no failures). No workflow was manually dispatched; the normal main push ran the isolated AI build and
  publisher successfully (run `49293016007`), and Tests/Security/real-handler integration also passed.

### SEC-013 — isolate data pipeline publishers and production configuration (owner: Codex)
- Goal: prevent catalog/map generator code from sharing GitHub release-write credentials, and prevent repository code
  selected from a non-`main` ref from receiving Supabase management credentials.
- Scope: read-only catalog/basemap/trails producers with non-persisted checkout credentials; short-lived artifacts;
  checkout-free, main-only release publishers; main gates for every secret-bearing basemap/trails/forests/forest-type
  job; fail-closed policy and mutation tests.
- Status: done — PR #289 merged as `1490afe` on 2026-12-15. Hosted PR checks passed (19 successful, 9 expected skips,
  no failures). The normal merge push ran `Catalog photos` successfully through the isolated producer/publisher
  boundary (run `49556567000`); post-merge Tests, Security and real-handler integration also passed. No data workflow
  was manually dispatched.

### SEC-014 — restrict privileged workflows to reviewed main ref (owner: Codex)
- Goal: ensure production credentials and privileged mutations cannot be reached by repository code selected from an
  arbitrary manual ref or by pull-request code.
- Scope: main-only gates for Supabase deploy, Android Store, production smoke, admin reset and production season
  replay; non-persisted checkout credentials; step-scoped admin credentials; PR-safe season-replay fallback; policy
  and mutation tests for every boundary.
- Status: done — PR #295 merged as `2a08d6b` on 2026-12-15. Hosted PR checks passed (16 successful, 3 expected
  skips, no failures); its season replay skipped database rules and used the no-secret fallback. The normal merge
  push completed Tests, Security, real-handler integration and the automatically triggered Supabase deploy (run
  `49617505951`). No privileged workflow was manually dispatched.

### SEC-015 — isolate Wave alerts OIDC capability to reviewed main (owner: Codex)
- Goal: prevent code selected from a manually dispatched non-`main` ref from receiving a job capable of minting
  GitHub OIDC tokens.
- Scope: main-only job gate before `id-token: write` is available; non-persisted checkout credential; fail-closed
  policy and mutation tests for both boundaries.
- Status: done — PR #299 merged as `2858fee` on 2026-12-16. Regression-first policy failed as expected on the old
  workflow (75/76; missing main gate and persisted checkout credential). After the fix, focused policy passed
  76/76, all Node CI tests passed 107/107, hosted PR checks passed (15 successful, 3 expected skips), and post-merge
  Tests, Security and real-handler integration passed. No Wave alerts or other production workflow was manually
  dispatched. GitHub reports scheduled run `49690625408` as successful on `main` / `9bde23c`, but its timestamp
  precedes the recorded merge, so the first unambiguous scheduled run after merge remains residual verification.

### OPS-002 — production outage: every v1 request answered 503 rate_limit_unavailable (fixed)
- Cause: `ip_rate_limit.endpoint` CHECK allowed only ('forecast','picks','regions','catalog'); every v1-*
  endpoint failed the limiter insert. Fail-open hid it until SEC-003 made the limiter fail closed
  (2026-11-22) — from then on nearly every app request got 503 («Сервіс тимчасово недоступний»).
  Reported by the owner from the app on 2026-11-26.
- Fix: PR #148 (merged 2026-11-26, deployed run 109; remote migration history shows 20261126100000):
  format check instead of a list, SQL regression (fails without the migration), Deno test that every
  rate-limited endpoint name passes the CHECK.
- Audit after the fix: every other list CHECK on tables written by v1 code matches the values the code
  writes (user_reports.reason, user_consents.doc, analysis_areas.size_km, hikes.status/closed_reason,
  region_change_log.source, push_devices.platform, rating_events.reason, friendships/guardian_links status).
  Mismatching lists remain only on retired Guardian v0 tables (BLK-009).
- Lesson for CI (Codex zone, suggestion): a staging/local integration run of the real v1 handlers against
  a migrated DB would have caught this; unit tests mocked the limiter RPC.

### OPS-003 — wave alerts job: 401 from v1-wave-alerts after OPS-001c (owner: Codex)
- Found by Claude 2026-12-04 (scheduled run): daily «Wave alerts» fails every day; since #194 with
  `HTTP 401 (unauthorized)` from our handler — key mismatch between the runner and the function environment.
  Details and the likely cause: BLOCKERS BLK-019.
- Status: merged — Codex PR #213 (merged 2026-12-06) adds a bounded legacy-key fallback only after the handler's
  exact `401 unauthorized`. Completion still requires one successful scheduled invocation (next daily run; the last
  scheduled run before the merge, 2026-12-05 14:23 UTC, failed as before).
- Done 2026-12-07: #213 alone did not help (2026-12-06 run still 401); Codex #221 (GitHub OIDC) merged 05:47 UTC and the
  scheduled run created 17:00 UTC succeeded (`users 0, areas 0, sent 0, skipped 0`). BLK-019 resolved.
- Update 2026-12-06: the first scheduled run after #213 (14:26 UTC, 27625b5) still got `401 (unauthorized)` and
  did not try a second key — the Management API gave the runner only one usable key. Blocked on owner key
  configuration (BLOCKERS BLK-019).
- Update 2026-12-07: Codex PR #221 replaces the hosted invocation credential with a short-lived GitHub Actions
  OIDC token. The function verifies GitHub JWKS plus the exact audience, immutable repository ID, `main` ref,
  workflow, event, hosted-runner and SHA claims; internal server-key callers remain compatible. PR and CI are done;
  completion still requires one successful owner-approved manual or scheduled live run.
- Update 2026-12-07: PR #221 merged as `e387834`; main CI and deployment are green. No Wave alerts invocation has
  run since the merge, so OPS-003 remains open only for the first successful scheduled or owner-approved live run.

### QA-002 — all deployed Deno entrypoints in blocking type check
- Status: done — PR #111 (merged 2026-11-22; full `deno check` is blocking).

## P1 — product correctness

### OPS-001 — restore the scheduled wave-alert job (owner: Codex)
- Goal: daily wave notifications run reliably and fail with enough diagnostics to distinguish Management
  API/key lookup failures from an Edge Function response failure.
- Evidence: scheduled runs `44909047424`, `45027103716` and `45211395928` all failed in `Send wave alerts`
  with curl exit 22; the latest failure is on `main` at `b710d10e` (2026-11-23).
- Safety: investigate through workflow metadata and non-production/local tests first; do not probe or mutate
  production from an agent branch.
- Status: done — PR #121 merged 2026-11-25. Local regression checks pass; the next scheduled invocation
  remains the live confirmation because agent branches do not call production.

### PROD-001 — rating sources, levels and public-pick limits (B3.7 + B3.2) (owner: Claude)
- Goal: users.rating gets real sources so levels, public picks, avatars by level and wave alerts work.
- Scope: reconcile docs/tasks/NEXT_TASK.md with ADR-012/013/019 and ADR-021 §21.10 first (write the
  reconciliation into the PR), then migration (rating events, award functions, limits), v1-me/v1-picks,
  Flutter display, tests.
- Status: done — spec PR #122; PROD-001a #123, PROD-001b #124, PROD-001c #125 merged 2026-11-25.
  Rating has its first source (+1 for private picks with server-verified EXIF, ≤ 5 / 7 days), levels honour
  the knowledge certificate, ADR-019 §19.10 limits are enforced, v1-me exposes pick permissions and the
  Flutter form/map show them. BACKEND_PLAN B3.7/B3.2 statuses and the pick form stress test — UI-001b.
  Further rating sources (B3.10 knowledge tests, B3.11 feedback, B3.8 community confirmation) — later.

### PROD-002 — region change when the offline map is not on this phone (owner: Claude; direct owner request)
- Goal: after a reinstall or on a new phone (map downloaded earlier on the account, but no file on the device)
  the Map tab offers a region change again — at most once per 30 days (PO choice 2026-12-10, ADR-016 §16.4 p. 6).
- Scope: client reports `map_on_device` (GET query / PATCH body) from the basemaps directory; v1-me rule
  `no_local_map` with a 30-day window; migration 20261210120000 extends the region_change_log source CHECK;
  Deno, SQL and Flutter tests; ADR/API/OpenAPI/DB_SCHEMA docs.
- Status: done — PR #235 (merged 2026-12-10 11:22 UTC); «Deploy to Supabase» on 82dcbac succeeded (migration
  20261210120000 + v1-me); test APK rebuilt 2026-12-10 12:12 UTC. Device check by the owner pending.

### UI-006 — map backdrop as a wallpaper behind a translucent map (owner: Claude; direct owner request)
- Goal: keep the look, remove pixelation on zoom (old art: 256×256 tile upscaled ~5×), try tilt parallax.
- Scope: owner-generated art as WebP; `MapWallpaper` under the map (Android translucentTextureView), style without
  background/mask outside the region; parallax ±4 % from the accelerometer, off for reduce-motion / hidden tab /
  background app. ADR-020 §9 p. 10.
- Status: done — #238 (wallpaper + parallax, merged 2026-12-10 14:15) and #240 (depth: blur sigma 1.6 + haze 18 %,
  soft region shadow; merged 16:25). Test APK rebuilt 16:34 UTC. Device check of smoothness and the blur strength
  (light / medium / strong) — owner.

### PROD-003 — share-card frames on sale (owner: Claude; direct owner request)
- Goal: the three «Поділитися» postcard styles (forest / autumn / winter) get the owner's frame art and go on sale.
- Scope: WebP frames + thumbnails (`assets/shop/share_card/`), shop thumbnail as a portrait card, forecast share card drawn
  inside the equipped frame, migration 20261211090000 enables `card_*`; SQL and Flutter tests.
- Status: done — PR #245 (merged 2026-12-11).

### PERF-002 — shop opens instantly (owner: Claude; direct owner request)
- Goal: the shop no longer waits for `/v1-shop` (edge function cold start + auth + RPC) on every open.
- Scope: last shop response stored per account (LocalStore `shop_<user>`), `shopProvider` streams cached → fresh;
  cache cleared before buy / equip and on pull-to-refresh; network failure keeps the cached shop. Profile background
  thumbnails (400 px, ≈ 30 КБ instead of 1080×720) on shop shelves.
- Status: done — PR #246 (merged 2026-12-11). Not measured: frame timings on a device (BLK-010).

### QA-003 — Flutter OpenAPI model compatibility check
- Goal: models in flutter_client/lib/data/models match openapi/v1.yaml for v1 endpoints.
- Scope: blocking CI guard for required and undocumented top-level JSON keys in 18 core models; keep the
  analysis weather/refresh contract aligned with the implemented server response.
- Tests: parser/unit negative cases, repository contract check, OpenAPI and workflow YAML parsing.
- Status: done — PR #118 (merged 2026-11-22).
- Residual: this focused guard does not prove nested anonymous object types, enum compatibility or runtime
  decoding; existing Flutter model tests and full PR CI remain required.

### QA-004 — run the Deno suite on shifted clocks in CI (owner: Codex; suggestion from the 2026-12-04 audit)
- Why: main went red on 2026-12-03 because a Flutter test compared a fixed date with the real clock (fixed in #208).
- Audit 2026-12-04 (Claude): `faketime -f +18d|+42d|+193d deno test …` (2026-12-22, 2027-01-15, 2027-06-15) →
  609 passed each, same as the real clock. Flutter cannot be run this way (flutter_tester hangs under libfaketime);
  its date-dependent code was reviewed by hand: tests either derive «today» from the real clock or use past fixed
  dates (stay past) — no time bombs found.
- Suggested scope: a non-blocking CI step `apt-get install faketime` + the three shifted Deno runs.
- Status: done — Codex PR #224 merged 2026-12-07 as `0d8a1bb`. The unit job runs the full suite at `+18d`, `+42d`
  and `+193d`, executes all offsets even after one fails, and reports the diagnostic step without blocking the PR.
  A policy guard prevents
  removal of the offsets, non-blocking mode or run-all behavior.

## P1 — UI/UX, accessibility, performance

### UI-001 — accessibility and responsive baseline
- Goal: primary screens survive compact size (320×640), large text (×1.6–2.0) and reduced motion.
- Scope: widget tests per tab; fix overflows found (auth screen first, AUD-FL-001).
- Status: done — PR #115 (merged 2026-11-22).
- Part 2 (UI-001b): tabs — Safety, Forecast (area with result), Catalog (AI banner not downloaded), species
  card, pick form. Status: done — PR #127 (merged 2026-11-25).
- Part 3 (UI-001c): friends, friend profile, safety guides, checklist, rescue card, SOS, name & handle,
  licenses. Found: friend profile trophies title and shelf at text ×2. Status: done — PR #137 (merged 2026-11-25).
- Part 4 (UI-001d): hike — compass along the route, return by own track and direct, Safety tab with an active
  hike (existing FakeHikeDevice). Found: hike card buttons at text ×2. Status: done — PR #139.
- Part 5 (UI-001e, 2026-12-04): screens added after part 4 — «Магазин» (shelves with art), «Спори», «Запрошення»,
  «Навчання», «Точки від друзів». Found: shop purse row overflowed by 81 px at text ×2 («Як заробити» did not
  wrap). Status: done — PR #212 (merged 2026-12-06).
- Part 6 (UI-001f, same branch/PR #212): quiz in progress (single/multi/order questions), «Ім'я й нік» with a locked
  handle, the hike I guard (SOS, coordinates for 112). No overflows found. All Flutter screens now have stress tests
  except the map and camera (platform views). Status: done — PR #212 (merged 2026-12-06).
- Not covered by stress tests yet: map (MapLibre platform view), capture/recognition flow (camera) — need
  fakes the project does not have.

### UI-002 — design tokens and shared components (owner: Claude)
- Goal: one source for colors, radii, typography and card styles (profile_hero.dart already defines the
  forest/parchment language) without changing approved looks.
- Part 1 (colors): semantic tokens `AppTheme.danger/success/warning`; 94 literal copies of token values in
  23 screens replaced; `test/design_tokens_test.dart` blocks new copies. Status: done — branch
  `claude/ui-002-design-tokens`. Merged as PR #128 (2026-11-25).
- Part 2 (headings): `AppTheme.appBarTitle` and `AppTheme.heading(size)` replace 33 identical Merriweather
  calls in 22 files (same TextStyle, guarded by test). Status: done — PR #131 (merged 2026-11-25); agent
  state reconciliation merged separately in PR #132.
- Not done on purpose: radii (12/14/16/20 px are not tied to roles — cards, chips and buttons mix them;
  naming numbers without a design decision would be churn) and a shared card decoration (only 4–7 identical
  uses). Revisit if the owner defines component roles.

### UI-003 — screen-reader labels, tap targets, text contrast (owner: Claude)
- Goal: Flutter accessibility guidelines pass on the main screens.
- Part 1 (labels + 48 px tap targets): `test/a11y/guidelines_test.dart` on 12 screens; gallery photo labels,
  «Очистити пошук» tooltips, compact buttons enlarged to 48 px. Exemption: forecast slot rename pencil
  (long-press on the tile does the same). Status: done — PR #142.
- Part 2 (text contrast): owner decided 2026-11-26 — one consistent style for the whole app → UI-004.

### UI-004 — one design system for the whole app (owner: Claude; owner request 2026-11-26)
- Part 1 (PR #144, on #142): bundled Inter/Merriweather (offline, real weights, no Google requests),
  `textMuted` #417351 and one orange #A84E08 (AA contrast), component themes; contrast test on 12 screens;
  screenshot harness `tool/screens/gallery_test.dart`. Status: done (#144).
- Part 2 (PR #145, on #144): `core/ui.dart` AppCard / AppTile / SectionTitle on all tabs (profile parchment
  tiles retired; hero and oak trophy shelf kept), heading roles 24/20/17, text scale 11–20, card radius 16.
  Status: done (#145).
- Part 3 (PR #146, on #145, owner request): 14 brand SVG tile icons (`assets/icons/tile/`, style of the tab
  icons) for profile, settings and friend profile; profile hero background slightly transparent.
  Status: done — #144, #145, #146 merged 2026-11-26.
- Residual check (2026-11-26, full-height screenshots of the species article and the analysis result):
  no remaining style mismatch — cards, section titles, muted text and pill tags are consistent; small
  radii (4–8) are progress bars, calendar cells and tables inside cards. UI-004: done (#144–#146).
- Screenshot harness `tool/screens/gallery_test.dart` now also shoots the analysis result and full-height
  long screens.

### UI-005 — quiet forest backdrop around the region map (owner: Codex; direct owner request)
- Goal: reduce the impression of empty white space outside the Home Region without enlarging or moving
  the region, while keeping the functional map as the clear focus.
- Finding: the #174 implementation was visually absent on a physical Android device because it depended
  on PMTiles detail outside the region, where no useful texture was available; symbol collision could also
  hide the decorative mushrooms.
- Device finding after #176: the backdrop became visible, but its single finite georeferenced image exposed
  oversized, sparse fragments while panning and did not read as a continuous quiet map.
- Scope: a bundled pale forest-map `fill-pattern` applied to the existing outside-region mask;
  it repeats without a rectangular edge, disappears above zoom 9.5 and retains the sage fallback if
  decoding fails. After rejecting the abstract first draft of #189, the owner approved an illustrated
  watercolor direction with recognizable mixed groves, meadows, river, lakes, reeds, trail and mushrooms.
- Status: #184, #189 and palette/performance follow-up #191 merged. The final follow-up used branch
  `codex/ui-005-backdrop-palette-perf`, code commits `8cd98f7` and `d7f0cd8` (2026-11-29).
- Verified: camera fitting, logical 512 px repeat and `regionPadding` are unchanged. The bundled PNG is now
  256×256 / 26,596 bytes; its decoded RGBA budget is 256 KiB instead of 1 MiB. Its 27 colors are constrained
  to the basemap palette and rendered without a translucent white veil. `flutter analyze` is clean; focused
  backdrop tests 9/9; full `flutter test` 452/452.
- Residual: confirm visual balance and measure frame times on a physical Android device using the #191 APK;
  native MapLibre composition and device jank are not measurable in Flutter unit tests.
- Update 2026-12-07 (owner request, Claude): the backdrop now stays at every zoom (no `maxzoom` 9.5) — the texture
  itself is unchanged; the offline map file is clipped exactly to the region border (ADR-020 §8), so nothing of the
  neighbouring region is drawn or visible under the mask. Needs a «Basemap» workflow run (`all`) by the owner after
  merge, then the in-app «Оновити офлайн карту».
- Update 2026-12-10 (owner report after the clipped files were published on 2026-12-09, Claude): the map is faster and
  steadier, but the backdrop still disappeared when zoomed in and looked like 3–4 changing layers — `fill-pattern` is
  drawn in screen pixels and cross-fades at every integer zoom. Owner approved the compromise: one canvas anchored to
  the ground around the region (same art and size at the start view), softer at high zoom. Branch
  `claude/map-backdrop-single-layer` (ADR-020 §9).
- Verified 2026-12-09: the owner's fresh `all` run #48341488900 on main after #230 passed all 29 jobs. The
  `basemap-data` release now contains 27 freshly published clipped PMTiles and 27 matching metadata files; no
  November asset remains. The remaining verification is the in-app update and physical-device frame timing
  (BLK-010), not another data rebuild.

### UI-006 — contain the Home Region camera and strengthen its border (owner: Codex; direct owner request)
- Goal: the region cannot be lost by dragging the map far outside its bbox, while zoomed-in exploration remains
  possible; its border remains readable over forests, roads and pale land.
- Scope: MapLibre viewport-aware target bounds derived from `v1-regions/{slug}/geometry`, current viewport,
  `regionPadding` and settled zoom; existing fit zoom remains the minimum and z17 the maximum. The border uses a
  screen-stable pale 6 px halo below a dark-green 3.25 px line.
- Status: done — PR #192 merged (branch `codex/ui-006-map-camera-border`).
- Verified: `flutter analyze` clean; focused camera/style tests 17/17; full `flutter test` 455/455;
  `git diff --check` clean.
- Residual: confirm the native MapLibre gesture constraint and border balance on the physical Android device.
  Broader frame-time profiling remains PERF-001 and Claude-owned.

### UI-008 — «живий» фон магазину (owner: Claude; direct owner request 2026-12-11)
- Goal: the shop's dark oak cabinets give way to the owner's light pine wall; hanging herb and mushroom bundles sway
  when touched, sun glints on the boards slowly breathe.
- Scope: `assets/shop/wall/` (wall 1024×1536 + 7 bundles with transparency, WebP), `features/shop/shop_wall.dart`
  (`ShopWallPanel` — every product group is its own wall panel; the wall is drawn at panel width (≈ 1:1 on a phone, owner
  2026-12-11: «не розтягувати на весь магазин») with leaves on top, moss at the bottom and as many planks in between as
  needed; `SunGlints` at 15 fps synced across panels; `ShopGarland` — damped swing, neighbours answer weaker, ticker only
  for 3 s after a touch, on the first panel; `PineWallShelf` — light pine shelves with iron brackets in the wall's tone
  instead of the dark oak planks), `BurnedTitle` — group names burned into the planks as part of the wall; group descriptions
  only in the item card — owner 2026-12-11). «Зменшити анімацію» — everything still. Tests: `shop_wall_test.dart`, `shop_test.dart`.
- Status: done — PR #247 (merged 2026-12-11). Not measured: frame timings on a device (BLK-010).

### UI-009 — own live elements for every shop group (owner: Claude; direct owner request 2026-12-11)
- Goal: every shop group panel gets its own living element, reacting to a touch (owner art, WebP).
- «Поличка трофеїв» — wrought-iron lantern on a nail, candle flicker lights the
  boards (15 fps with the glints), slow heavy swing on touch; «Листівки» — three postcards on clothespins that flutter
  faster than the herb bundles, neighbours answer. `ShopGarland` generalised (items, `SwingStyle`, grip).
- «Значок моїх точок»: the great tit was cancelled by the owner (BLK-022, too costly); instead a pocket compass on a nail
  (owner art; needle cut out, the dial under it rebuilt from the 90°-turned rose) — swings on touch, the needle keeps north
  and spins around it, then settles; no ticker without a touch.
- Status: done — PR #248 (merged 2026-12-11). Not measured: frame timings on a device (BLK-010).

### UI-010 — shop item card redesign (owner: Claude; direct owner request 2026-12-11, mockup approved)
- Goal: the item card (bottom sheet) looks like part of the shop wall and reads better.
- Photo on the left, ~half the card width, in a pine frame with a cream mat; minimal idle animation (6 s loop: the
  frame barely sways on its nail, the photo slowly «breathes», a soft glint crosses the glass once). Runs only while
  the card is open; still under «reduce motion». Profile backgrounds show the full picture decoded to the frame size.
- Pick markers and share cards: no frame, shown larger on their own (owner 2026-12-11) — the marker sways on its tip
  and floats, the card swings as if on a clothespin.
- Right column: group in small caps, title (Merriweather 20), price tag, status. Group description as a craft-paper
  note; wallet line with a honey progress bar; when spores are short the main button is «Як заробити спори» (no grey
  disabled button). Pine strip with a handle on top of the sheet.
- Status: done — PR #252 (merged 2026-12-11).

### UI-011 — compact shop (owner: Claude; owner chose ideas 1+2+3 on 2026-12-11, mockup approved)
- One shelf per group that scrolls sideways (all items in one row; the right edge fades out when the row overflows).
- Items in small pine frames (profile backgrounds, trophy shelves, share cards); pick markers stand on the plank without
  a frame; price tag and name under the plank; the equipped item has a check on the frame corner.
- The group's live element sits beside its burned-in title instead of above it (bundles, lantern, compass, postcards).
- The wallet is a wooden plaque in the app bar («140 ⊕»), tap → «Як заробити спори»; the white purse card is gone.
- Shop height on a 412-wide phone: ~1.4 screens instead of ~2.4. Large fonts: rows grow instead of overflowing.
- Status: done — PR #255 (merged 2026-12-11).

### UI-012 — trophy shelf fills the item-card frame (owner: Claude; owner request 2026-12-12)
- In the item card the shelf is a 768×512 composed picture (frame + cabinet bays) in the pine frame, like profile
  backgrounds, instead of a small thumbnail on a cream mat.
- Status: done — PR #259 (merged 2026-12-12).

### UI-013 — sticky profile header (owner: Claude; owner approved the mockup on 2026-12-12)
- The «Профіль» title, gear and green hero card are gone. Top of the tab: level on the left, a large photo slightly left
  of centre, finds and points on the right, the points bar under them.
- Next to the photo: up to 4 bought profile backgrounds as small pictures without frames (owner, 2026-12-12; the
  equipped one always among them, with a check); tap → equip at once.
- The header is pinned: while scrolling the photo moves away, finds and points join the level in one row, and the
  background turns semi-transparent (72 %, no blur) so the trophy shelf slides under it; level, finds, points and the
  bar sit on solid plates and stay readable.
- Status: done — PR #261 (merged 2026-12-12).

### UI-014 — Recognize tab header: search + forest eye, basket, backpack (owner: Claude; mockup approved 2026-12-12)
- Search replaces the «Розпізнати» title; on the right three drawn buttons with short event-driven animations:
  forest eye (AI: blinks every ~9 s, shutter on tap, ↓ badge / progress ring while the model is missing or loading;
  tap opens the AI panel with the old banner and recognition history), basket (filters sheet «Кошик грибника»;
  bounce on tap, a mushroom drops in and the tag shows the filter count), backpack (all photos offline; arrow bobs
  once, fills with progress and percent, check + hop when complete; tap opens the offline card in a sheet).
- The AI banner, «Довідник грибів» title, offline card and the two chip rows are gone from the list; selected filters
  show as removable chips with the species count under the search.
- While typing the buttons give way to «Скасувати». The header is pinned and turns semi-transparent (72 %, no blur).
- Animations stop under other routes / tabs and with «reduce motion»; nothing redraws at rest.
- Status: done — PR #262 (merged 2026-12-12).

### UI-015 — profile: animated level background, brown tab, compact cabinet, «Лісова скриня» (owner: Claude; owner request 2026-12-12)
- Header background is the standard level forest again (glow, rays, floating spores) — muted towards warm brown
  (owner: «насичений зелений сильно кидається в очі»); a bought background shows instead when equipped. Spores run on
  a shared 15 fps clock (`profileSporesClock`), stop when the page is scrolled, under other routes/tabs and with
  «reduce motion»; the scrolled header is semi-transparent through colour alpha (no Opacity layer, no blur).
- Photo sits in the middle of the header height; with no bought backgrounds a small «＋» card opens the shop.
- The points bar is always on the same solid plate — same size before and while scrolling.
- Trophy cabinet rows are compact (`kProfileCabinetRow` = 128).
- The tile list (shop, gifts, friends, shared picks, learn, settings) is replaced by a 3×2 grid of drawn wood slices
  with short tap animations (pouch hops and spills spores, gift lid pops, small mushroom waves its cap, map unrolls,
  book flips a page, knife folds and opens); friend requests show as a badge. Guest profile unchanged.
- Tab background: «Хатинка грибника» (owner, 2026-12-12) — one seamless owner-generated cabin picture
  (`lib/features/profile/profile_cabin.dart` `CabinScene`, `assets/profile/cabin_scene_*.webp`): log wall with a window
  and a jar shelf behind the trophy cabinet (a seam-to-seam log band stretches the wall when the cabinet is taller), the
  table right under the cabinet, basket, boots and stove under it, a rug at the bottom. The lantern band was cut. The
  profile buttons are owner-generated objects lying on the tabletop in two perspective rows (pouch, gift, porcini, map,
  field guide, knife) with paper labels; tap → short motion, then the screen opens. Live details: a lantern by the
  window (sways and flares on tap) and a ginger cat on the rug (wakes up on tap). Tap-only animations, reduce-motion
  aware; decorations are excluded from semantics.
- Trophy cabinet in the cabin (owner, 2026-12-13): narrower (window frame and jar shelf visible; never narrower than
  three medals, `kCabinCabinetMinWidth`), a gear on the frame corner opens «Шафа трофеїв» settings with a «Задня
  стінка» switch — off leaves the frame and shelf planks with a light shade, the cabin logs show through. Stored only on
  this phone (`LocalStore` key `cabinet_back_wall`); friends always see the cabinet with its back wall. The cat sleeps
  by the stove (top edge of the rug). Objects lie strictly on the tabletop in a checkerboard (back/front in turn, so they
  are bigger), with kraft-paper tags (hole, serif text, slight tilt) resting on the
  object's lower edge). The level bar sits on a honey-wood plank with a dark groove filled with honey.
  The old «Лісова скриня» wooden slices (`ProfileChest`, `ChestPainter`) were removed; `profile_chest.dart` keeps only
  `ChestItem`, `ChestEntry` and the tap timings. Owner approved the mockup and asked for the PR (2026-12-13).
- Status: done — PR #263 (merged 2026-12-13).

### UI-016 — friend profile in the same «Хатинка грибника» (owner: Claude; owner request 2026-12-13, option A)
- `FriendProfileScreen` keeps its avatar card (friend's `profile_bg`, avatar, name, @nick, level, relation, server
  action buttons) and shows the trophies in the same `CabinScene`: the friend's `trophy_shelf` cabinet always with its
  back wall, no settings gear, only a gift object on the table («Подарунки», «скоро» → snackbar). None of the owner's
  profile buttons. No server or database change, no new assets; the privacy rules of ADR-021 §21.2 are unchanged
  (no points, progress bar, friend count, points, coordinates, region, phone, email).
- `CabinScene` puts a single entry in the middle of the front row.
- No light margins (owner, 2026-12-13): the friend's background runs full width from the very top, under a transparent
  app bar with cream title and menu, straight into the cabin; the page background is the cabin brown.
- Status: done — PR #264 (merged 2026-12-13); the full-width background commit landed after the merge and goes in
  with UI-017.

### UI-017 — friend's table: share a pick, ask to be Guardian, group trip, centred photo (owner: Claude; owner 2026-12-13)
- Friends only (`relation == friends`): objects on the friend's table in a centred checkerboard (`slotsFor(n)`):
  map «Поділитися точкою» → sheet of own private picks (`fetchMap(mine)`, own + private + not shared with me) →
  `POST v1-picks/{id}/shares` with this friend; lantern «Наглядач» → confirm → `v1-guardian` `invite` (or
  `accept_invite` when the friend asks me), tags «запит надіслано» / «ваш Наглядач» / «просить вас»; backpack
  «Груповий похід» — «скоро» (B8 not built, BLK-023); gift «скоро». Strangers see only the gift.
- Photo 168 dp and the name, level and relation centred; background full width under a transparent app bar.
- Existing server endpoints only; no server or database change. Backpack art from the owner (WebP, halo removed);
  the Guardian lantern is the owner's standing lantern (WebP, halo removed).
- Owner 2026-12-13: strangers see only the header and the trophy cabinet, no cabin; the header is compact (photo 118,
  nick, level and relation in one row) and fades into the cabin logs; the wall lantern lost its leftover white areas
  (enclosed white regions removed, the flame kept). Name burned into a honey-wood plate with brass nails
  (`FriendNamePlate`), @nick on a kraft-paper tag (`CabinTag`) under it; no @nick in the app bar once the profile is
  shown. Table tags lie level, parallel to the table edge (no tilt; one line per row). Smooth seam between the header
  and the cabin in both profiles (`CabinSeamFade`): the header bottom (square corners) darkens into the cabin logs and
  the cabin top fades out of the same colour; in the own sticky header the fade weakens while scrolling.
- Status: done — PR #266 (merged 2026-12-13).

### UI-018 — translucent navigation bar (owner: Claude; owner request 2026-12-13)
- Buttons untouched (icons, labels, colours, sizes). Profile tab and every screen opened in it: warm matte parchment
  (`0xE6F3E3C4` → `0xE0EBD6B0`) with a thin dark-wood top edge — light enough that the green and orange labels stay
  readable over the dark cabin logs (a darker brown would make them unreadable without changing the buttons). Only
  on the profile root the page runs under the bar (`extendBody`), so the cabin rug shows through; on screens opened in
  the tab (`PageDepthObserver` on the profile branch) pages end above the bar with the log colour under it. Guest
  profile list gets the bar height as bottom padding. Other tabs: white at ~88% for now (colour to be chosen later).
- Status: done — PR #269 (merged 2026-12-13).

### UI-019 — trophy cabinet: two shelves, full wall width, «Прибрати трофеї» (owner: Claude; owner request 2026-12-13)
- Three themed shelves → two: «ЗНАХІДКИ Й СЕЗОНИ» (finds, species, seasons) and «ПОХОДИ, ДРУЗІ Й ЗНАННЯ» (hikes,
  friends, knowledge); unknown groups go to the last shelf. Up to five medals visible per shelf (`kShelfMedals`; four
  on a 360 dp phone), the rest scroll sideways. Progress («3 з 10») is a small tag on the medal's top edge instead of
  a separate line, so shelves are lower (`kProfileCabinetRow` 112, real height ≈126 instead of ≈145).
- In the cabin the cabinet spans the whole wall (side 2%), covering the window and the jar shelf; the wall lantern
  hangs on the frame's top-left corner. Friend cabin uses the same compact rows.
- Cabinet settings: new switch «Прибрати трофеї» (`cabinetHiddenProvider`, phone only, generic `LocalFlag`): the
  cabinet disappears, the whole wall with the window and jars is visible, the lantern hangs by the window and the
  settings button stays on the wall. Friends always see the cabinet.
- Status: done — PR #271 (two shelves) and PR #272 (full wall, «Прибрати трофеї»), merged 2026-12-13.

### UI-020 — cabin window by season and time of day, lantern lit from evening (owner: Claude; owner request 2026-12-13)
- Owner's 12 window pictures (winter/spring/summer/autumn × day/evening/night) cleaned (alpha fringe), normalised to
  372×500 and converted to WebP (`assets/profile/window/`, 610 KB). The old window painted into the wall picture is
  covered with logs; the new window hangs on the left of the wall (`CabinWindow`) and shows the season and time of
  day of the viewer's phone clock (own and friend profile). `cabinDayPartOf`: evening = ±1 h around sunset (and
  dawn), night after that, by a per-month sunrise/sunset table for Ukraine.
- Lantern is lit from evening to morning and unlit in the day (`lantern_unlit.webp`, made from the lit one — owner
  may generate a better one). `CabinClock` re-checks every 5 min while the cabin is on screen.
- The cabinet hangs at the top of the wall (top-aligned, 6 dp) and covers the window fully: the window is drawn only
  with «Прибрати трофеї»; under a short cabinet (friend with few trophies) plain logs show.
- Status: done — PR #273 (merged 2026-12-13).

### UI-021 — lantern on the wall, window through a glass cabinet, trophies shown at once (owner: Claude; owner 2026-12-14)
- Owner's unlit lantern replaces the one made from the lit picture (`lantern_unlit.webp`, same 175×420 canvas).
- The lantern no longer hangs on the cabinet frame: it stays on the wall next to the window. Window and lantern are
  drawn behind the cabinet when it has no back wall (visible through it) or when the cabinet is hidden; a cabinet with
  its back wall still covers them fully.
- «Дошка постійно завантажується»: the last trophies answer is saved on the phone per account (`me_trophies`, without
  `new_labels` so the greeting is not repeated) and the cabinet shows it at once while the fresh request runs
  (`cachedTrophiesProvider`); cleared on sign-out/account deletion with the cached profile.
- Status: done — PR #275 (merged 2026-12-14).

### UI-022 — profile nav bar: brown gradient glass, bigger opaque icons, cream labels (owner: Claude; owner 2026-12-14)
- Profile tab and screens opened in it only; other tabs unchanged.
- Bar: transparent cabin-wood brown, transparency as a gradient — the top edge next to the cabin almost clear, denser
  towards the bottom; no top border, so the cabin flows into the bar.
- Icons 36 → 42 and fully opaque; idle icons only slightly desaturated (`saturationMatrix(0.45)`), the active one in
  full colour. Labels cream, the active one honey-gold, with a crisp 1 px shadow (no blur).
- Status: done — PR #277 (merged 2026-12-14).

### UI-023 — certificate «Знавець грибів» framed on the cabin wall (owner: Claude; owner 2026-12-14)
- Owner's frame and paper (WebP `cert_frame.webp` 87 KB, `cert_paper.webp` 221 KB); text drawn by the app in
  Merriweather, large enough to read on the wall (owner: «не видно, що написано» — frame size unchanged): «СЕРТИФІКАТ»,
  «знавця грибів», name, «пройдено всі тести «Навчання»», date, «Грибний Радар» signature. Long names (profile limit
  30) wrap onto 2–3 lines at spaces, hyphens or underscores (`certificateNameLines`).
- Shown when the server has `certified_at` (all «Навчання» tests passed); hangs between the lantern and the jar shelf,
  visible like the window (cabinet without back wall or hidden). Switch «Показувати сертифікат» in the trophy
  cabinet settings (phone only, default on; disabled until certified). Friends do not see it.
- Tap: the frame swings on its nail, a glint runs across the glass, and the certificate opens nearly full-screen to read
  (pinch to zoom, «Закрити»); no navigation (owner 2026-12-14). One glint when it appears; nothing in reduce motion.
  Settings sheet is now scrollable (three switches).
- Reward (owner 2026-12-14): small button «Отримати нагороду · +50 спор» on the enlarged certificate, once per account.
  Server: rule `certificate` (50, no hold) in `reward_rules`, `certificate_reward(user, claim)` RPC (service_role only),
  `GET v1-quiz` → `certificate_reward {amount, claimed}`, `POST v1-quiz/certificate/reward`; one claim and one ledger
  row per account enforced by unique keys; guests and uncertified users refused. ADR §21.6.3.
- Status: done — PR #278 (merged 2026-12-14; deployed to Supabase 11:51 UTC).

### UI-024 — profile header: spores keep drifting while scrolling; spores balance (owner: Claude; owner 2026-12-14)
- Owner: «анімація на фоні профілю закінчується навіть при маленькому скролі — потрібно, щоб не закінчувалась» →
  the header background animates at every scroll position (still 15 fps; stops only off-screen or in reduce motion).
- Spores balance as a third cream chip (spore coin + «N спор») under finds and points; in the collapsed header it sits in
  the same row. Tap opens «Спори». Hidden while the balance is unknown (offline). Gallery profiles get a balance.
- Status: done — PR #281 merged 2026-12-14.

### UI-025 — cabin-style bottom sheets: trophy card and trophy cabinet settings (owner: Claude; owner 2026-12-14)
- Owner: «налаштування шафи трофеїв та розширена інформація про трофей мають бути у відповідному стилі, а не просто
  білий фон». New `showCabinSheet` / `CabinSheet` (`cabin_sheet.dart`): parchment gradient inside a dark wood rim,
  wooden peg handle, brown ink, Merriweather titles, a diamond divider (as on the certificate), honey switches, honey
  progress groove (as the level bar). No blur.
- Used by the trophy card (own and friends' profiles) and the cabinet settings.
- Status: done — PR #284 merged 2026-12-14.

### UI-031 — «Навчання» as the mushroom picker's library (owner: Claude; owner 2026-12-16)
- Owner's art: cabin library backdrop (bookcase, window, lantern, candle, rug), 7 leather books with blank plates,
  padlock with twine, gold ribbon bookmark, green wax seal, lined notebook page with pencil mushrooms.
- Learn tab: modules are books on the shelves (3 / 2 / 2) — Roman number on the plate, title in gold foil; passed —
  wax seal, open — gold ribbon hanging over the shelf (sways), locked / soon — darkened with a padlock tied below.
  «Пройдено N з 7» brass plaque on the bookcase cornice; note pinned in the low compartment (how to get the
  certificate, guest hint, disclaimer). Rug and floor at the bottom (room for the cat). Lantern and candle glow.
- Tap a book → cabin sheet (scored / practice, wait notice) or why it is closed.
- Quiz and result on the notebook page (three bands: drawings keep proportions, lines stretch), dark-wood desk,
  wooden buttons; passed result shows the wax seal; text fades near the corner drawings.
- Status: done — PR #301 merged 2026-12-16.

### UI-032 — animated rewards: spore coins into the jar, honey drops into the level bar (owner: Claude; owner 2026-12-16)
- Owner: «Нарахування хочу що б відбувались анімовано, одночасно проявляється банка спор, і якщо нарахування наприклад
  від кота тоді спора вилітає як монетка та через весь екран і прилітає в банку і банка поповнюється. Так само як і бали.»
  Owner's art: gold mushroom coin, honey drop (`assets/rewards/`).
- Owner 2026-12-16 (review): no new level bar — drops fly into the existing one; the jar shows bottom-left; in the shop
  spores are added / subtracted on the existing balance plaque.
- Phase 1 (this item): app-wide layer (`MaterialApp.builder`) with a queue and `RewardTarget`s — what is already on
  screen: the profile level bar (points), the shop balance plaque (spores). 1–8 coins / drops fly in arcs with a
  sparkle trail (coins flip); the target glows on each arrival, its number rolls, «+N» floats by it, «Новий рівень: …»
  on the bar. Profile (owner 2026-12-17): **no jar at all** — spores (cat gift, certificate +50, one-time awards) fly
  to the «Спори» balance plaque by the photo; from under the certificate dialog the plaque is lit above the dimming;
  if the plaque is scrolled away, the coins just fly and fade. Elsewhere with no plaque on screen — the jar
  bottom-left on a dark «glass» badge (counter, label).
  Points wait in the queue until the level bar is visible (quiz → back to the profile). Spending is reversed (coins fly
  from the plaque to the buy button). Haptics on arrivals, no sound.
  Guests — nothing; reduce motion — the badge with the result, no flight.
  Wired: certificate reward (from the button), download bonus (replaces the toast; the «sign in» toast stays),
  quiz points (result), shop purchase (spend from the buy button). Client reads `amount` / `balance` the server
  already returns.
- Phase 2 (PR claude/reward-feed): server reward feed — `GET v1-me?rewards=1` (credited, not yet shown; server-side
  `users.rewards_seen_id`), `POST v1-me/rewards/seen`; the app asks on start / resume / after a changing request and
  plays every spore award from it (≤3 one by one, more — one «поки вас не було»). Certificate and download now play
  from the feed (no double coins); points stay local (quiz result).
- New one-time awards (owner 2026-12-16, amounts — owner): first shop purchase, each new level, first point shared with
  a friend, first friend, first hike, first analysis area formed (+ suggested: first verified find, first postcard,
  first passed test). One-time awards are NOT listed in «Як заробити».
  Done in phase 2 (owner 2026-12-16 «Суми підтверджую»): +10 purchase / share / area / find, +15 friend / hike,
  +5 postcard / test, +20 each level (51 / 201 / 501 / 1001); rules in `reward_rules`, cron
  `queue_milestone_reward_claims`, not retroactive (`starts_at`), postcard via `POST v1-me/milestone`. ADR-021 §21.6.5.
- Then: the cat client (PROD-004 front) fires a burst from the cat.
- Status: done — PR #302 (phase 1) and #303 (phase 2) merged 2026-12-16; main green, deployed.

### PROD-004 — cat gift: 2–5 spores once a day, any cabin room (owner: Claude; owner 2026-12-16)
- Owner: «Так 2-5 спор, одноразово в день, в будь якій кімнаті. Тобто що б отримати бонус від кота його ще потрібно
  пошукати. Ні в гостей ж немає профілю і тому немає ніяких нарахувань, ні рейтингу ні балів ні спор.»
- Backend (this item): rule `cat_gift` in `reward_rules` (min 2, max 5, window 08:00–21:00 Kyiv, switch), SQL
  `cat_gift(user, claim)` — per-user per-day gift time (hash), random amount chosen by the server, one claim per Kyiv
  day, guest refused; `reward_award` now takes the claim's amount when set (other kinds unchanged).
  `GET v1-me?cat=1`, `POST v1-me/cat-gift`; «за що» shows «+2–5». ADR-021 §21.6.4, REWARD_CHAINS, API.md.
- Client part 1 (profile, owner 2026-12-16): the cat sleeps by the stove in the profile cabin; a tap makes it stir,
  **the 3rd tap within 6 s wakes it** → `POST v1-me/cat-gift` → spores fly from the cat to the balance plaque (reward feed);
  no gift today → a kraft tag above the cat. Then it walks out of the room (a tap while walking — it meows once),
  comes back after 40–90 s, sits, washes, lies down and falls asleep again by the stove.
  Sprites: the owner's six green-screen clips (walk, sit, wash, lie, wake, meow) keyed and joined by
  `flutter_client/tool/art/cat_sprites.py` → `assets/cat/*.webp` (animated WebP) + `cat_clips.g.dart`.
  Walking is foot-locked (ground speed measured with optical flow, one speed for every clip); the wake clip no
  longer slides while the cat stands up («пролітає»). Reduce motion — the cat stays still.
- Client part 2a (porch): the same animated cat sleeps on the doormat of the «Друзі» porch; 3 taps wake it and claim
  the same daily gift (one gift a day in total — the server decides). The old static porch cat and its two images
  are removed; the gift call is shared (`features/cat/cat_gift.dart`).
- Client part 2b (library): the cat sleeps on the braided rug under the «Навчання» bookcase, same 3 taps and gift.
  Also fixed: on a very tall screen the library picture was stretched vertically (OverflowBox took the screen
  height) — now it keeps its proportions and the floor colour continues below.
- Client part 3 — the cat's own life (owner 2026-12-17): «Кіт коли спить він має бути не рухомий. Кіт має бути лише
  в якійсь одній кімнаті… Кіт має жити своїм життям».
  - One cat for the whole app (`CatLife`), always in one room only (profile, porch, library); the schedule depends
    on time alone and is saved between launches; after a long absence the cat simply sleeps in some room.
  - Sleeps still (one frame, no frame timer); wakes by itself, strolls, sits, washes, lies down; walks out of the
    room to another one, enters from the edge. Balance: sleep ≈ 63 %, sit/wash/lie ≈ 11 %, walk ≈ 5 %, on the way
    between rooms ≈ 20 %; ≈ 4 min in a room.
  - Gift only when woken (3 taps on the sleeping cat); then it walks out to another room. Taps on a walking cat —
    it meows once. Guests have no cat at all (owner 2026-12-17). No cat in a friend's profile.
  - Reduce motion: no walking on screen — the cat disappears and appears.
- Status: done — backend PR #300; client parts 1, 2a, 2b, 3 — PRs #306, #307, #308, #310 (all merged).

### UI-030 — porch: friends from the mugs, nothing under the nav bar (owner: Claude; owner 2026-12-15)
- «Мої друзі» open only from the mugs (count tag next to them); no list under the porch.
- Under the porch: the owner's steps down to the forest path (colour matched to the porch, top rows cross-faded
  into the porch floor, so no seam) down to the bottom of the screen; an outdoor doormat in front of the door with
  the cat sleeping on it.
- The doormat lies on the front of the porch floor (porch and steps are one scene), clear of the bench and threshold.
- Sheets (friends, requests, sent, search, blocked — the chest now opens a sheet too) open up to the table, so the
  mugs and the guest book stay visible; they use the cabin parchment sheet (wooden frame, brown ink, paper friend
  cards, wooden buttons) and keep their content above the nav bar.
- «Запросити друга»: modern brown «mushroom» gradient backdrop with a warm glow, wooden sign title, parchment
  notes, plank section title, wooden/cream buttons, brass bonus plate. One «Поділитись посиланням» button sends the
  link together with the postcard picture (the link is also copied, in case the target app drops the caption). «Точки від друзів» opens as an ordinary page.
- Status: done (#294); the invite gradient and «Поділитись посиланням» were pushed after the merge — PR open again.

### UI-029 — «Друзі» as the cabin porch (owner: Claude; owner 2026-12-15)
- Owner's art (WebP, 944 KB total): porch with the door closed and ajar, bell, letters on a line, mailbox (closed /
  open with letters), map, mugs (painted steam removed — live steam instead), guest book, chest with padlock, signpost.
- Things are buttons: door → «Запросити друга» (opens with warm light), mailbox → incoming requests (count tag),
  letters → sent requests, guest book → search by @нік, map → «Точки від друзів», chest → blocked (only if any),
  signpost → group hikes «скоро». Decor: bell swings (by itself on new requests), steam ribbons over the mugs,
  lantern lit evening/night, fireflies over the path in the evening, the cat by the door.
- Friends list below the picture on the porch boards; nav bar see-through as in «Профіль».
- Perf: one 15 fps FrameClock for steam and fireflies, stops when another screen or sheet is on top or with reduced motion.
- Status: done — PR #292 (merged 2026-12-15).

### UI-028 — invite postcard picker (owner: Claude; owner 2026-12-15)
- «Запросити друга»: a postcard with QR and code — plain or in a shop share-card frame; not bought ones are locked.
- Next (separate task): the friends tab as the cabin porch — waiting for the owner's generated art.
- Status: done — PR #291 (merged 2026-12-15).

### UI-037 — settings: notifications & permissions, reduce motion; first-run permission prompt (owner: Claude; owner 2026-12-19)
- Owner: «Зараз всі додатки просять доступ … відразу після встановлення, ми також … а в налаштуваннях дати можливість
  це все відключити, або знову включити». No separate cat switch — «Менше анімації» is enough.
- First run (`permissions_intro.dart`): right after entering the app, once, a cabin sheet «Щоб нічого не пропустити»
  explains notifications (account only: friend requests, Guardian alarms, waves on your areas) and location (points,
  hike, SOS), then «Дозволити» shows the system dialogs, «Пізніше» — none. Nothing to ask (already decided / phone
  silent / no Firebase in the build) — no sheet. Asked flag in the local store — never asked twice.
- Settings → «Сповіщення й дозволи»: notifications switch — off: confirm (warns that SOS and «не повернувся вчасно»
  alarms stop), FCM token deleted on this phone, local flag `pref_push_on=false` so «Друзі» does not register it again;
  on: system permission, the token goes to `PUT v1-friends/push`. Blocked in the phone — the row opens phone settings.
  Location — state («Дозволено» / «Дозволити» / «Змінити»); not asked yet → system dialog, otherwise phone settings
  (an app cannot revoke its own permission). States re-read when returning from phone settings.
- Settings → «Вигляд» → «Менше анімації»: app-wide `disableAnimations` (background, table objects, cat, glints) —
  every live element already honours it; turning it on does not rebuild screens. The phone's own setting wins.
- No server change: the server drops a device whose token FCM rejects. Guests see only location.
- Status: done — PR #319 (merged 2026-12-19).

### UI-038 — friends tab: porch roof under the sign (owner: Claude; owner 2026-12-19)
- The top of «Друзі» was a flat dark band behind the «Друзі» sign. Owner's art: the porch roof seen from below —
  rafters, plank ceiling, a swallow nest on the right (2172×724 → `assets/friends/roof.webp` 1086×333, 55 KB).
- The picture is cut where the rafters meet its bottom beam and covers the porch's own top strip (rafter stubs,
  62/1448 of the porch), so the roof's rafters stand right on the porch beam — no seam. Full width, sign over the dark
  left part; on a screen where the status bar + app bar are taller than the picture the same dark ceiling fills above.
- Fix 2026-12-19 (main red after #322): by day the porch scene put a non-Positioned empty box in its Stack (no
  fireflies), and inside the roof Stack (loose constraints) that shrank the whole scene to 0 — door, mugs, map stopped
  taking taps by day only (night runs passed). The empty box is Positioned now, the roof Stack passes the list width
  through; a test checks the porch at day / evening / night.
- Status: done — PR #321 (merged 2026-12-19).

### UI-036 — the shop as a showcase scene (owner: Claude; owner 2026-12-18)
- Owner: the shop and settings rooms did not work — a room used as wallpaper behind a list of goods competes with it.
  Chosen: «Магазин як вітрина-сцена» (settings — calm, UI-035). Owner's art: one picture 830×1896 (beam with an iron
  hook, plank wall, counter, floor) and five objects on magenta, keyed to transparent WebP (despill, no pink halo).
- `shop_vitrina.dart`: the picture fills the screen (cover, top centre, as `CabinRoom`); objects are placed in picture
  pixels, so they stay on the wall and the counter on any phone. Each object is a button, like the profile table:
  three framed paintings on the wall → «Фон профілю»; on the counter a trophy shelf → «Шафа трофеїв», a spore chest →
  «Спори», a tin of map pins → «Значок точок», a postcard rack → «Листівки». Short kraft tags under them; the full
  group title is read by the screen reader. Tap: the object comes alive (sway / hop / spin, 0.6 s) and opens its
  panel; reduce motion — opens at once. A group the server does not sell — no object; an unknown new kind — a tag on
  the wall.
- Panel of a group: the same plank wall (`wall.webp`), goods on pine shelves with brass prices as before (three per
  row, markers four); item card unchanged. The panel watches the shop — after buying or equipping it updates in place.
- Guest / empty shop — a parchment note on the wall between the paintings and the counter; the server note — on a
  brass plate on the counter front. Balance plaque in the app bar unchanged.
- Owner 2026-12-18: the lantern was too small for the hook; instead of it a useful thing — a kraft bag «Мої покупки»
  (owner's art) hangs by its twine loop on the picture's hook and sways on tap. The loop goes through the hook: its
  inner edge rests on the bottom of the hook, and the hook's left half (cut from the same picture, `hook_front.webp`)
  is drawn over the rope — one strand behind the hook, the other in front. It opens everything bought, from all
  groups, on the same plank wall — each group its own shelf; the item card there equips or returns the default. Nothing
  bought yet — a note; a guest — how to buy. The paintings are a bit narrower so the bag's tag does not cover them.
- The lavka picture (`assets/spores/lavka.webp`) is no longer used — deleted. Assets: `assets/shop/vitrina/` ≈ 510 KB.
- Status: done — PR #315 (merged 2026-12-18).

### UI-039 — friend's point opens on our map; friends' points glow on the map (owner: Claude; owner 2026-12-19)
- Owner: «Чому точка від друзів відкривається лише в гугл картах? В першу чергу … на нашій карті…, а додатково …
  гугл карті. Також позначення точки від друга на карті має відображатись по іншому можливо навіть з анімацією.»
- Pick card opened outside the map (points from friends) — first button «Показати на карті»: the card closes, the
  «Карта» tab opens, the camera flies to the point (z16) and gold rings spread from it for 7 s. «Відкрити в Google
  Картах» stays below. A point outside the home region (not on our map) — a toast pointing to Google Maps.
- Map: under every friend's point a soft gold glow on the ground «breathes» (2.4 s); ~11 frames/s, only while the map
  tab is visible and there are friends' points; reduce motion — steady glow and a still ring. Two circle layers under
  the markers (`app_picks_shared_glow`, `app_pick_focus_ring`), the feature gets `shared`. No server change: friends'
  points were already on the map in the home region.
- Owner 2026-12-19 («мапа ж є на стіні в вкладці друзі»): the «Точки від друзів» screen is the porch's own map — it
  flies from the porch wall to the top of the screen (Hero), on the same porch logs (`logs.webp`, a two-log strip cut
  from the porch picture, repeated down). Points are kraft notes pinned with brass pins, slightly askew: mushroom,
  name, from whom and when; tap — the pick card; the place icon on a note — straight to our map with the rings.
  Empty / error — one pinned note. No new art.
- Status: done — PR #322 (merged 2026-12-19).

### QA-010 — hidden-bug audit: time of day, solar date, small screens / big font (owner: Claude; owner 2026-12-19)
- Owner: «Які подібні проблеми ще можемо впіймати або знайти?» (after the porch vanished by day, #324).
- Time of day: full suite run at local 00:38 / 06:40 / 18:42 / 21:44 (TZ shift). Found: hike «Час повертатися» took
  the sunset of the phone's calendar day — wrong near midnight / for another time zone. Fixed: `solarDate` (day by the
  sun at the route start) + test under 5 time zones. All 12 window season×daypart pictures exist.
- Stack sizing: no other non-Positioned empty child in a loose Stack.
- Overflows (gallery at 320×568, 360×640 font ×2, landscape ×1.3): terms screen — «Продовжити» unreachable on a small
  phone (150 px); region picker (353 px); analysis day tiles and the «best day» line. All fixed.
- New permanent test `test/a11y/gallery_stress_test.dart`: every gallery screen × 3 stress cases, no overflow (174).
- Not done: other dates (faketime hung) → QA-011.
- Status: done — PR #326 (merged 2026-12-19).

### QA-011 — run the full suite on other dates: summer, New Year's Eve, 29 Feb (owner: Claude; owner 2026-12-19)
- Owner: «Тоді запам'ятай що треба прогнати тести в майбутньому.» Follow-up of QA-010: tests ran at other hours of
  the day, but not on other dates — libfaketime hung `flutter test`.
- One time source: `lib/core/app_clock.dart` — `clock.now()` (package `clock`, works with `withClock` and the
  widget-test fake clock) plus a test-only shift. All `DateTime.now()` in lib/ and test/ replaced.
- `test/flutter_test_config.dart`: `TEST_NOW='2027-07-15 12:00' flutter test` runs the whole suite from that local
  date (the clock keeps going, also with `pump`). Without TEST_NOW — real time.
- `test/clock_guard_test.dart`: no bare `DateTime.now` / `package:clock` in lib/ or test/; TEST_NOW reaches plain
  and widget tests.
- First run found 4 tests that built «today» with the phone's clock while the app used another day (forecast weather
  age, safety weather card, analysis today scene, learn pause) — fixed by the same clock in tests.
- Status: done — PR #327 (merged 2026-12-20).

### UI-046 — «Безпека»: три зони, туристична мапа, розмита зелена панель (owner: Claude; owner 2026-12-21)
- Owner: «Далі вкладка безпека… Колірна палітра така як зараз»; chose zones from the mockup; «додай пульсацію і
  роби вкладку»; «навігаційну панель, мабуть так само як в вкладці розпізнати».
- Layout: warnings on top (air alert, notices, dangerous weather), then zones marked like forest trail blazes:
  «Біда зараз» (SOS, 112/101/102/103 buttons right under it — they were at the very bottom, coordinates as a GPS
  screen, light signal), «У поході» (hike, guardian, compass / checklist / rescue card in one row), «Знати
  заздалегідь» (numbered guide cards, dangerous mushrooms with a red label). One list, no sub-tabs — SOS is never on
  another page.
- Look: same palette; topographic contour lines drawn in code once per screen size (no picture, not scrolling);
  SOS as an emergency button with a metal rim that fills red while held; notices as a warning sign; air alert — big
  red block with pulsing rings (only while there is an alert; still with reduced motion); «no alert» as a calm pill.
- Nav bar: frosted dark-green glass like «Розпізнати»; the map shows through only on the tab itself, pages opened
  in it end above the bar.
- Owner 2026-12-21: «переноси похід на карту». The hike card now opens from a «Похід» button on the map
  (bottom-left, orange with the elapsed time while a hike runs); «На карті» stays on the map for route points and
  «Готово» returns to the card. «Безпека» keeps a «Похід» row with the state and a jump to the map (opens the card).
  ADR-022 §22.3 note added in DECISIONS.md.
- Status: done — #348 (merged 2026-12-21).

### UI-045 — mini card photos: mushroom centred and whole (owner: Claude; owner 2026-12-21)
- Owner: «фото які на міні карточках потрібно трохи поправити так що б гриб був чітко в центрі і не обрізаний»;
  «Ще залишились обрізані, наприклад 12».
- Analysis: 326 species, 135 with photos; the mini card shows the first photo — 135 thumbnails. The card's photo box
  is wider than tall (1.0–1.57 by phone width and font size, 1.09–1.35 on usual phones), 79 of the photos are
  portrait, so `BoxFit.cover` cut caps / stems; ~45 cut at an edge, ~20 off-centre.
- Fix: the mushroom's frame on every thumbnail (`data/catalog/thumb_boxes.json`) — found locally by two salient-object
  models (rembg U²-Net + IS-Net, union of both — one often sees only a cap or one mushroom of a group;
  `scripts/catalog_sync/detect_thumb_boxes.py`, run by hand), four group photos fixed by hand. `build_app_catalog.py`
  crops the thumbnail to the card shape (480×400) with the mushroom in the centre of a safe zone that survives any
  card shape and the moss; tall mushrooms that cannot fit — the photo is zoomed out and the edges are filled with the
  same photo, blurred (as on the species page). Thumbnails renamed `-0-c.webp` / `thumbs-c.tar` so phones that saved
  the old ones fetch the new ones; the old `thumbs.tar` stays in the release for old builds. Full photos unchanged.
- Note for CI (Codex): `data/catalog/thumb_boxes.json` is not in the catalog workflow's paths — a box-only edit needs
  a manual run; `scripts/catalog_sync/test_thumb_crop.py` is not in CI yet.
- Status: done — #346 (merged 2026-12-21).

### UI-044 — mini card colours stronger (owner: Claude; owner 2026-12-21)
- Owner: «Кольори на міні карточках зроби трохи більш насичені, а то взагалі ледь видно».
- Strength at the bottom roughly doubled: deadly 0.66, poisonous 0.55, red-listed 0.58, conditionally edible 0.52,
  edible 0.48 (was 0.26–0.42). The bottom of the card is under the moss, so the full colour now holds up to a third
  of the panel (`kToneHold`) and only then fades towards the name. Order and rules unchanged.
- Status: done — #340 (merged 2026-12-21).

### UI-043 — «Розпізнати»: frosted moss-green nav bar, muted moss, pre-decoded (owner: Claude; owner 2026-12-20)
- Owner: «проаналізуй на декодування вкладку, і зроби навігаційну панель прозоро мутно зеленою»; «трохи фон
  приглушити».
- Nav bar on this tab: frosted glass with a moss tint (BackdropFilter blur 12 — only on this tab, the filter stays in
  the tree switched off elsewhere), light labels, icons unchanged. The moss goes under the bar only on the tab itself
  (`recognizeStackObserverProvider`); history / camera end above the bar; the grid's last row scrolls above it.
- Muted moss: background saturation 0.72, brightness ×0.8; card moss a little less (0.85 / ×0.9), so the cards'
  moss stays livelier than the ground.
- Decoding: the moss tile and both moss edges join the background warm-up of room pictures, so the tab opens without
  an empty frame. Catalog thumbnails are small and cached as bytes — nothing else big here.
- Owner («Мох на фоні 6 Мб? Ти його не переформатовував?»): the file is a 610 KB WebP; 6 MB was the decoded size
  (1254² × 4 bytes). Now decoded at the size it is shown (`moss_art.dart`, ResizeImage): the 360 dp tile → 945 px on
  a 2.6× phone (≈ 3.4 MB), the card edges at card width / side-strip height; warm-up uses the same providers (same
  cache key). Looks the same.
- Status: done — PR #336 + #338 (merged 2026-12-20).

### UI-042 — «Розпізнати» on moss, mini cards grown over with moss and tinted by edibility (owner: Claude; owner 2026-12-20)
- Owner: «загальна Тема зелена … мохом фон закласти … якщо гриб отруйний або смертельно отруйний міні карточку
  зробити і відповідному кольору, червоному, а їстівний в зеленому, червонокнижний в золотому, і колір б зникав
  ближче до назви з низу до верху»; then «так ніби карточки поросли мохом і з моха виросли», верх і боки теж.
- Background: the owner's moss (`assets/textures/moss.webp`, full 1254 px) tiled under the whole tab; the search
  header is transparent at rest and darkens to moss shade on scroll; status bar icons light.
- Mini card colour from the bottom up, fading towards the name (`cardTone`): deadly — dark red, stronger and higher;
  poisonous — red; red-listed (not poisonous) — gold; conditionally edible — orange; edible — green; inedible /
  unknown — none. Danger beats the Red Book. Badge on a white pill when tinted.
- Moss around every card (`moss_fringe.webp` — the owner's generation, magenta keyed out with colour unmixing):
  a clump along the bottom (corners climb higher), the same edge mirrored hanging from the top, a seamless side strip
  (`moss_side.webp`) on both sides; base outside the card fades into the background moss. Half of the cards mirrored
  (stable per species). Text kept clear of the moss; taps on moss open the card. Expanded species card unchanged.
- Status: done — PR #334 (merged 2026-12-20); nav bar, muted moss and pre-decoding in UI-043.

### UI-041 — tab switch: no white flash, opens at once (owner: Claude; owner 2026-12-20)
- Owner: «При переході з вкладки на вкладку, по перше довго відкривається інша вкладка. І при переході блимає білий
  фон.»
- Causes: the big room pictures (porch, library, attic, shop, cabin; ~6 MB each decoded) were decoded only when a
  room was first opened — for a few frames the room stood empty (light background), then the art popped in. And the
  UI-040 cross-fade faded the NEW tab in from transparent, so an unpainted new tab showed through.
- Fix: `room_art_warmup.dart` — the room pictures are decoded in the background after start (800 ms delay, one by one
  with a frame between), so rooms open at once. Bottom tabs: the new tab is shown at once underneath (taps work
  immediately); the previous one lies on top and fades out in 150 ms, starting only after the new tab painted its
  first frame — no empty screen shows through. «Менше анімації» — instant.
- Owner («А інші вкладки декодувались? Наприклад прогноз чи карта»): first in the queue — the map wallpaper
  (`map_wallpaper.webp`, ~6 MB decoded, Android), the profile background and trophy cabinet chosen in the shop.
  Forecast, «Розпізнати» and «Безпека» have no big pictures (drawn in code / small icons).
- Owner («Зроби так щоб карта запускалась заздалегідь»): the «Карта» branch is preloaded with the app
  (`StatefulShellBranch(preload: true)`); `MapPreloadGate` mounts the map itself 2 s after start, off screen and
  without animations — MapLibre engine, style, forests and layers are ready when the tab opens. Opened earlier —
  the map starts at once. No location access at start (the map asks only on «my location»).
- Status: done — PR #332 (merged 2026-12-20).

### UI-040 — cat gift exactly once a day; tabs work offline; smoother, faster transitions (owner: Claude; owner 2026-12-20)
- Owner: «Перехід між вкладками зроби більш плавним і швидким. Кіт вже не дає спори, він має чітко раз в день давати
  спори. Також вкладки навчання, друзі, точки від друзів і так далі не працюють без інтернету.»
- Cat (PROD-004): the gift used to appear at a random time 08:00–21:00 Kyiv — before it the woken cat gave nothing
  (`not_ready`) and walked away, which looked like «the cat no longer gives spores». Migration
  `20261220100000_cat_gift_daily.sql`: window from midnight Kyiv — the FIRST wake of the day always gives 2–5 spores;
  still once a day (server). Client: no connection / server error — a note over the cat instead of silence (the gift
  waits until the end of the day).
- Offline: `OfflineCache` (`lib/data/local/offline_cache.dart`) — the last server answer on the phone, per account;
  no connection → the saved one; any other server error is shown as before. Used by friends (list, invite, friend
  profile), «Навчання» overview, points from friends, pick cards, own points, «Спори», avatars. Quiz attempts still
  need the server (answers are checked only there, ADR-023) — offline they show the usual «немає зв'язку». Deleted
  account → saved data erased. Shop already worked offline.
- Transitions: bottom tabs cross-fade in 170 ms (were an instant jump); screens inside tabs open with a fade and a
  slight rise in 220 ms, back 180 ms (were 300–450 ms); iOS keeps the native swipe-back. «Менше анімації» — instant.
- Status: done — PR #328 (merged 2026-12-20); tab fade reworked in UI-041.

### UI-027 — compact shop, see-through nav bar, brass spore tokens (owner: Claude; owner 2026-12-15)
- Shop: lantern, compass and postcards off the wall (kept in code for later), header = burned title only, goods higher.
- Nav bar in «Профіль» more transparent; shop and «Спори» show their picture through it.
- «Спори» → «Як заробити»: amounts on brass spore tokens instead of red wax seals.
- Status: done — PR #288 (merged 2026-12-15).

### UI-035 — calm settings; shop as a showcase scene (owner: Claude; owner 2026-12-18)
- Owner didn't like the shop and settings rooms. Analysis: unlike the profile (objects in the scene ARE the buttons),
  both were a painting used as wallpaper with a recoloured list on top — art and UI compete, nothing reads well.
- Settings (done here): calm — no room picture. One material: warm light paper full width (`kSettingsPaper`), a
  narrow walnut beam bar with the wooden name sign, plain ink section titles, one-colour brown icons (`InkStamp`, no
  rings), hairline rules, «Завантажити» as a light honey link (contrast ≈ 4.9:1), thin honey progress «N з 4»,
  «Видалити акаунт» separate at the bottom in red ink. Opens as an ordinary screen above the nav bar.
  The workshop picture is no longer used anywhere — removed (241 KB).
- Shop: the owner generated the art (objects on magenta instead of green) — done as UI-036.
- Status: done — PR #314 (merged 2026-12-18).

### UI-034 — map wallpaper moves only on a noticeable tilt (owner: Claude; owner 2026-12-17)
- Owner: remove the slight constant drift of the background behind the map; it should move only on stronger swings.
- Dead zone ≈ 6° (1.0 m/s² of acceleration difference): hand tremor, steps and light rocking do not move it; past it
  the shift starts softly (smoothstep, no jerk) and reaches full at ≈ 20° (3.4 m/s², was 15°). Sensor smoothing raised
  (lerp 0.2 → 0.12) so a single jolt does not twitch it. Any usual phone position still becomes the centre.
- Values proposed to the owner; not confirmed yet — two constants in `map_wallpaper.dart` if the feel needs tuning.
- Status: done — PR #313 (merged 2026-12-18).

### UI-033 — shop in the lavka, settings in the workshop, library under a clear nav bar (owner: Claude; owner 2026-12-17)
- Owner: the library must have the same nav bar as the profile; the workshop suits «Налаштування» better, the shop
  needs its own picture. Owner's art: the mushroom picker's lavka (shop) 934×1684 — bell, dried herbs, brass scales on
  the left; lantern and a shelf of jars on the right; a counter with a spore box and parcels.
- The picture was wider than a phone, so the plank wall was stretched (vertical boards — no visible seam) and whole
  log courses were added on the edges: 934×2004, nothing on the edges is cut. `assets/spores/lavka.webp` 224 KB.
- Shop: `CabinRoom` on the lavka (the herb garland was tried and removed — owner 2026-12-17).
- «Налаштування»: a cabin room too — the workshop; sections are parchment notes on nails
  (`CabinWallNote`) with burnt titles; tiles on the paper use brown ink with no white card (`PaperInk` scope in
  `core/ui.dart`); «Видалити акаунт» stays plain, red ink. Opens as a see-through room.
- «Навчання» opens as a see-through room (like the shop and the porch): the library floor goes under the clear nav bar.
- Owner 2026-12-17 (review): bigger goods — still three per row (markers four), each item fills ~90 % of its cell
  (markers 85 %), scaled from the screen width, ×1.0…×1.5; the price plate and the title grow with it (a bit slower).
- Settings buttons in the room's style: icons are «ink stamps» (the brand drawing in brown ink, red for «Видалити
  акаунт») in a thin brass ring (`InkStamp`); offline data rows are notebook lines with a dashed rule, honey tick /
  pale ring for the status; «Завантажити» is a wooden plank button; brass trash icon; a honey progress bar «N з 4»
  under «Офлайн дані»; taps glow honey instead of grey.
- Owner 2026-12-17: no herb garland in the shop and settings — goods and notes start right under the beam.
  `CabinRoom` counted the app bar twice (the body already sits under it) — a 56 px empty band below the beam is gone.
  Marker titles (four per row) keep the base size so they are not cut.
- Status: done — PR #312 (merged 2026-12-17). The shop moved to the showcase scene (UI-036), the settings to light
  paper (UI-035); the lavka and workshop pictures are removed.

### UI-026 — «Спори» on the attic, shop in the workshop (owner: Claude; owner 2026-12-14)
- Owner's art (WebP): attic 282 KB (round window painted out — the jar stands there), workshop 241 KB, jar 126 KB,
  six earn drawings ~160 KB. Shared `CabinRoom` (`cabin_room.dart`): the picture fixed to the screen, transparent bar
  with a back button and a wooden name sign, content clipped under it; `BrassPlate` for the server note.
- «Спори»: the jar on the attic beam with a golden glow (radial gradient, no blur); inside — golden star pollen
  that twinkles at 15 fps (`sporeJarClock`, stops off-screen and in reduce motion); fill grows with the balance; tap —
  the jar swings and the pollen flares. Balance on a wooden plank under the beam. «Як заробити» — sheets on three
  papers in turn (notebook page with a torn edge and a brass pin, kraft on green tape, burnt-edge parchment on a nail)
  with a drawing per rule and the amount on a red wax seal; history — a ledger (date margin, green plus, red minus);
  «Не зараховано» — a note on a red pushpin. «Нараховується» stays a simple note for now (owner: later).
- Shop: the workshop wall behind the pine panels; same bar and sign; note on a brass plate. (2026-12-17: the shop moved
  to the lavka, the workshop is now the «Налаштування» room — UI-033.)
- Shop (PO 2026-12-14): groups sit straight on the workshop wall — no panel backgrounds; light titles with a dark
  outline, oak shelves. The panel art (owner's workshop board) is kept only for the error/guest panels.
- Status: done — PR #285 (merged 2026-12-14).

### PERF-005 — catalog photos decoded to their on-screen size (owner: Claude; direct owner request 2026-12-21)
- Owner asked whether the photos in «Розпізнати» are decoded to size.
- Found: the mini cards in the grid were fine — a thumb (420–480 px) is about the size of the card on screen. But
  `CatalogPhoto` always decoded the whole file: the same thumb in 40/48/72 dp squares (article lists, safety guides,
  recognition results) took 0.73 MB each instead of 0.12–0.39 MB; the blurred backdrop behind a whole photo decoded the
  full 1080 px photo (~6 MB) just to blur it.
- Fix: `catalogPhotoDecoded` — `ResizeImage` to the frame (cover → `coverDecodeWidth`, otherwise frame width; never
  larger than the original); the blurred backdrop is decoded at 96 px. Tests in `catalog_photo_test.dart`.
- Status: done — #347 (merged 2026-12-21).

### PERF-004 — fast tab switching (owner: Claude; direct owner request 2026-12-15)
- Owner: switching tabs is slow, low fps is clearly visible.
- Cause: the shell toggled `Scaffold.extendBody` when entering/leaving «Профіль» (and when a page opened in it), which
  changed the bottom MediaQuery padding of the whole body — every tab in the IndexedStack (map included) rebuilt and
  re-laid out on every switch. Measured in a test: 6 tab switches rebuilt each other tab 6 extra times; now 0.
- Fix: `extendBody` is always on; a custom `navigatorContainerBuilder` (`tabBranches`) gives each tab its own constant
  inset (ordinary tabs end above the bar; «Профіль» root and cabin rooms go under it), so a switch only changes the
  visible index. Keyboard height is taken into account.
- Image cache raised to 200 MB so the big cabin/porch/shop pictures are not decoded again on every return.
- Status: done (#297). Needs a check on the phone.

### PERF-003 — shop at a steady 30–40 fps (owner: Claude; direct owner request 2026-12-11)
- Cause: glints and the lantern flame ran on tickers — a ticker asks for a frame on every vsync (60/s) and Impeller
  redraws the whole screen each frame, even when nothing changed; plus per-frame-expensive effects (blurred shadows on
  every frame and price tag, blurred text halo, blurred burned-in titles, a mask over each overflowing shelf, `screen`
  blend for glints).
- Fix: one shared `FrameClock` (timer, 15 steps/s) for all glints and the flame — a frame only when the phase steps;
  stops when the shop is covered, a sheet is open, or «reduce motion». Lantern ticker only while it swings. Item-card
  photo on its own 30 fps clock. Shadows without blur (two offset copies), text halo without blur, burned titles from
  offset copies, the shelf fade as a plain gradient strip, glints with normal blending.
- Guard: `test/shop_perf_test.dart` (no tickers at rest, ≤ 15 clock steps/s, clock stops under other screens and
  sheets, no blur/mask in the shop tree and code).
- Status: done — PR #257 (merged 2026-12-11). Real fps: device measurement (BLK-010).

### UI-007 — light and dark app themes; night-lit trophy showcase (owner: Claude; owner idea 2026-12-03, future)
- Goal: a theme switch in Settings — «Світла / Темна / Як у системі». In the dark theme every element goes dark (cards,
  text, buttons, map basemap, profile header, shop, catalogue, safety screens), with the same AA contrast test as today.
- Signature piece: the trophy showcase at night, like a lit school display case in a dark corridor — warm LED strip
  under the top of each bay casting light down the back wall, light gliding over earned medals, locked ones in half
  shadow, a faint diagonal glass reflection, lights fade on in ~1 s when the profile opens. Drawn by the app over the
  same shelf images (works for every shop shelf), no extra art.
- Prerequisite: shelves cut into frame + bays — done (PR #209; night lighting already drawn). Status: future — start when
  the owner asks.

### PERF-001 — measured hotspots (owner: Claude)
- Goal: measure rebuilds/frame time on map, forecast, catalog lists, profile animation; optimize only proven
  hotspots. Device measurements need the owner (BLK-010).
- Part 1 (static + widget-test measurements): camera photos decoded at full size in 58×58 capture
  thumbnails (3 × 3.7 MB for 720p) and in the 220 px pick preview (up to 1600 px) → decode to the box
  (`core/image_decode.dart`), thumbnail 0.22 MB. Checked and not a hotspot: animated stickers do not repaint
  the mini-map (Opacity layers, 0 map repaints / 60 frames — guard test); infinite animations stop on
  reduce-motion and inactive tabs (go_router TickerMode); history thumbnails are already 320 px.
  Status: done — PR #129 (merged 2026-11-25).
- Remaining: frame timings on a real device (BLK-010).

## P1 — release

### CI-001 — explicit workflow permissions and production-secret scope
- Goal: GitHub workflows never inherit unknown token permissions, and production secrets reach only the
  shell steps that use them.
- Scope: explicit read-only permissions for deploy/smoke; step-scoped Supabase/DB/smoke credentials;
  masking for dynamically fetched anon/service-role/JWT values; blocking repository guard.
- Tests: repository inventory plus negative cases for missing permissions, unreviewed writes, production
  write access, unmasked dynamic credentials and job-level production secrets.
- Status: done — PR #119 merged 2026-11-22; `Tests`, `Security` and `Deploy to Supabase` passed on merge SHA
  `b710d10e`.
- Residual: repository-default permissions remain unobservable through the current GitHub API, but explicit
  workflow declarations no longer rely on that setting. Live production smoke remains intentionally outside
  agent branches.

### CI-002 — make data workflows safe and useful on dependency PRs (owner: Codex)
- Goal: secret-dependent data-generation jobs do not fail noisily on Dependabot PRs, while generator/unit
  checks remain blocking and real scheduled/manual generation still fails closed.
- Evidence: PR #3 (`actions/checkout@7`) fails `Forests data / Supabase public config` with exit 5; PR #23
  also fails that step and separately fails `Forest type / OSM labels` with curl exit 22 after producing no
  artifact. Dependabot PRs do not receive repository secrets, so the Management API fallback cannot be a
  required PR check. The OSM download failure needs separate reproducible diagnostics before a code change.
- Status: done — PR #126 merged 2026-11-25. Dependabot PRs now run generator validation and artifact smoke
  checks while heavy secret-dependent jobs remain limited to schedules/manual dispatch.

### CI-003 — validate artifact action majors before repository-wide upgrade (owner: Codex)
- Goal: exercise both upload and download, including payload integrity, before Dependabot PRs #22/#23 replace
  every artifact action reference with Node 24 majors.
- Evidence: PR #22 is green but its `download-artifact@v8` steps exist only in publish jobs skipped on PRs;
  PR #23 still points at a stale pre-CI-002 head with unrelated data-job failures.
- Status: done — PR #133 merged 2026-11-25. The blocking `Tests` workflow uses
  `upload-artifact@v7` and `download-artifact@v8` for a one-day smoke artifact and verifies the downloaded
  bytes with `cmp`. The first PR runs exposed eventual consistency immediately after upload for both name-
  and ID-based lookup, so the download is keyed by the immutable upload output `artifact-id` and gets one
  bounded retry after five seconds. Follow-up: PRs #3/#22/#23 were refreshed against merge SHA `be5d0dc`,
  all current checks passed, and all three are clean/mergeable; owner review and separate merges remain.
- Follow-up CI-003b (Codex PR #232, 2026-12-10): the old Dependabot heads became stale while the validated majors ran
  successfully on every `main` test. A fresh combined branch replaces every remaining
  `upload-artifact@v4` / `download-artifact@v4` with v7/v8 and adds a repository guard that rejects a legacy
  major. This removes the artifact actions from the Node 20 compatibility path; checkout/cache/setup actions
  are deliberately outside this focused change. Status: done — PR #232 merged as `16ee999` on 2026-12-10.

### CI-004 — remove remaining Node 20 action runtimes in reviewed stages (owner: Codex)
- Goal: move each remaining GitHub Action family to a Node 24-compatible major only after checking its upstream
  runtime, inputs, breaking changes and a real hosted signal; keep repository guards against accidental downgrade.
- CI-004a checkout: all 25 references in 17 workflows use `actions/checkout@v7`; its used inputs remain compatible,
  and the repository has no `pull_request_target` / `workflow_run` trigger affected by v7 fork hardening. A policy
  guard and mutation test reject any other checkout major. Status: done — PR #236 merged as `7654a86` on
  2026-12-10.
- CI-004b cache: all six production `actions/cache` / `actions/cache/restore` references use v5 (Node 24); a PR-only
  save→restore chain exercises both action paths on GitHub-hosted runners, and policy mutation tests reject legacy
  majors. Status: done — PR #239 merged as `d98a607` on 2026-12-10.
- CI-004c setup-python: all eight references in seven workflows use v6 (Node 24), retain Python 3.12 and run only on
  GitHub-hosted runners compatible with the upstream minimum. A policy mutation test rejects legacy majors. Status:
  done — PR #241 merged as `f28c5bd` on 2026-12-10.
- CI-004d setup-node: the blocking Tests workflow uses v6 (Node 24) with unchanged Node 24/npm cache inputs. Policy
  tests reject legacy setup-node in active workflows. `codex-autonomy.yml` remains v4 and owner-gated under the
  manual-only rule; agents must not change it without a direct owner instruction. Status: done — PR #243 merged as
  `81da66d` on 2026-12-11.
- CI-004e setup-java: all Android and Basemap references use v6 (Node 24) while retaining Temurin JDK 21/25, Gradle
  cache inputs and Java compiler annotations (`problem-matcher: true`). A policy mutation test rejects legacy majors.
  Hosted Android built the test APK successfully with v6; Basemap remains protected from PR execution and is covered
  by the pinned JDK/toolchain policy. Status: done — PR #244 merged as `39ccc085` on 2026-12-11.
- CI-004f setup-cli: v3 with CLI pinned to 2.1.4, policy guard added. Status: done — PR #249 merged on 2026-12-11;
  the first post-merge deploy passed. Follow-up: CI-004g.
- CI-004h release action: the only `softprops/action-gh-release` reference moves from v2/Node 20 to v3/Node 24 with
  unchanged Android release inputs and a repository guard against legacy majors. Status: done — PR #260 merged as
  `2dd9e168` on 2026-12-12; the mutating publish job remained skipped on the PR and no release was published.
- CI-004i setup-deno guard: all seven active references already use `denoland/setup-deno@v2`, whose current v2.0.5
  release declares the Node 24 runtime. A repository policy and mutation test now reject a legacy major without
  changing any workflow. Status: done — PR #265 merged as `5dc792e` on 2026-12-13; all hosted checks passed.
- CI-004j autonomy setup-node: the owner directly authorized this previously gated stage on 2026-12-13. The sole
  remaining v4 reference moves to the reviewed v6 without changing the disabled-by-default gate, triggers, Node 22
  toolchain or workflow commands; the repository guard now covers it. Status: done — PR #267 merged as `a701c74`
  on 2026-12-13; all hosted checks passed and the workflow was not enabled or dispatched. CI-004 has no remaining
  Node 20 action references.

### CI-004g — tighten the Supabase setup-cli guard (owner: Codex; review of PR #249 by Claude, owner request 2026-12-11)
- Context: CI-004f (PR #249, merged) moved `supabase/setup-cli` to v3 with CLI pinned to `2.1.4` and added
  `validateSupabaseSetupCliAction` in `scripts/ci/check-workflow-permissions.mjs`. The first post-merge «Deploy to
  Supabase» run passed with v3.
- Gap 1 (false pass, reproduced): the step region ends only at a following step that starts with `- name:`, `- uses:` or
  `- run:`. If the next step starts with `- id:`, `- if:`, `- env:` (or any other key), the region runs on and a
  `version: 2.1.4` of a later step satisfies the check while the `setup-cli` step itself has no pin. Probe:
  `- uses: supabase/setup-cli@v3` followed by `- id: other` / `uses: some/action@v1` / `with:` / `version: 2.1.4` → passes.
- Gap 2 (false alarm): a quoted pin `version: "2.1.4"` (or `'2.1.4'`) is rejected although it is the same pin.
- Suggested fix: bound the step by any next list item at the same indentation (`\n\s*-\s+[\w-]+:`) or parse the
  workflow YAML and read `with.version` of each `supabase/setup-cli` step; accept plain or quoted `2.1.4`. Add mutation
  tests for both cases (next step starting with `- id:`; quoted pin).
- Optional hardening (owner/Codex decision, consistent repo-wide policy first): v3 is a composite action that installs
  Bun and npm packages at run time; pinning it to the reviewed commit `689adcf` instead of the floating `v3` tag reduces
  supply-chain surface. The repository currently pins action majors everywhere, so do this only as a policy change.
- Scope: CI guard and its tests only; no workflow behaviour change, no deploy dispatch. Status: done — PR #253 merged
  as `620a7f9` on 2026-12-11; same-indent step boundaries, exact `with.version` scope and quoted pins are covered.

### DEP-001 — root production dependency refresh (owner: Codex)
- `@supabase/supabase-js` 2.120.0, `dotenv` 18.0.10 and `sharp` 0.35.6; unused `@supabase/server` and
  `@supabase/ssr` removed. Root smoke tests cover initialization, parsing and image encoding; dependency audit is
  clean. Status: done — PR #234 merged as `b5c1e1f` on 2026-12-10.

### AND-001 — separate test APK from store release
- Goal: store artifacts never signed with the public test key.
- Status: done — PR #117 (merged 2026-11-22).
- Residual: the first store-signed AAB still requires owner-held signing credentials (BLK-011).

### IOS-001 — create and validate the iOS target (owner: Codex; owner dependencies remain)
- Status: blocked_macos_and_apple_configuration (source preparation possible: ios/ target, Info.plist texts)

## Product plan — open items (source: docs/BACKEND_PLAN.md §0, verified against code 2026-11-26)

Each item keeps its plan ID. Take only items of your zone; set the status here when you start (branch name)
and when the PR is open/merged. Details, ADR links and acceptance criteria are in the plan rows.

### B3.4 — edit / delete own pick (owner: Claude)
- Done — #152, #153, #156 merged and deployed 2026-11-26 (incl. «Відкрити в Google Картах»).
### B3.11 — «Знайшли?» feedback after a trip (owner: Claude)
- Done — #155 merged and deployed 2026-11-26.
### B3.8 — confirmation of a public pick by a reply find, per ADR-019 §19.5 (owner: Claude)
- Done — B3.8a #157, B3.8b #163 merged and deployed 2026-11-26.
### B3.12 — reports on picks (owner: Claude)
- Goal: `pick_reports`, re-check, −50 on a confirmed report. Status: POSTPONED by the owner 2026-12-02 — no reports
  while there is no moderation (BLK-014). Do not start.
### B3.10 — knowledge tests → certificate (owner: Claude)
- Goal: sets `users.knowledge_certified_at` (column exists since PROD-001), unlocks the two top levels.
  Status: in progress — designed with the owner (ADR-023, 2026-11-26): #166 server, #168/#170 module 1, #169
  «Навчання» screen merged; #171 (15 questions, 3 per topic) and module 2 «Ліс і гриб» #173 merged. Next:
  modules 3–7, one at a time, only when the owner asks («Модуль 3 напишу, коли скажете»).
### B6.1 — copy of own data (owner: Claude)
- Done — #154 (owner: no app button; SQL for support requests). Follow-up with B3.11/B3.8 data — #164 merged; part 2 (spores, shop, quiz, referrals, shares, forecast views) — #206.
### B2.4 — «poisonous never» in the forecast (owner: Claude)
- Done — #151 merged 2026-11-26.
### B9.4 / B9.5 / B9.6 — share a private pick · invites · gifts (owner: Claude)
- Done — B9.4a #172, B9.4b #175 merged and deployed.
- B9.5 invites — done: B9.5a server #183, B9.5b app (invite screen, Play Install Referrer) #187 merged
  2026-11-28. B9.6 spores — owner took them 2026-12-02; logic in ADR-021 §21.6.1. Tasks, in order:
  - B9.6a server — done #197 (merged 2026-12-02): accruals as chains of checks (PO 2026-12-02, `docs/REWARD_CHAINS.md`):
    no triggers on business tables; cron `process_reward_claims` → `reward_claims` → steps → hold → award; rules,
    kill switch, revoke in `reward_rules` / `revoke_reward_claim`; `GET v1-me?spores=1`.
  - B9.6b server — done #198 (merged 2026-12-02): `shop_items` (19 items, all disabled until art), `user_items`,
    `user_equipped`; `shop_buy` chain; `v1-shop` GET / POST buy|equip.
  - B9.x rating points onto the same chains (`rating_events`) — waits for the owner (BLK-018). Spores in the data
    export (B6.1 part 2) — #206.
  - B9.6c app — screens done, #202 merged: «Магазин» (PO 2026-12-02: a «Магазин» button, goods on
    shelves bought for spores) and «Спори». Still to do after art (B9.6d): pictures of goods and applying the equipped
    profile background, trophy shelf, pick marker and share-card style.
  - B9.6d art (owner): prompts for all 19 shop items ready — `docs/assets/shop_item_prompts.md` (8 profile backgrounds,
    3 shelves × 2 seamless textures, 5 map markers, 3 share-card frames; sizes and safe areas per place in the app).
    Album stickers — after the open album questions. Done 2026-12-06: 8 profile backgrounds, pine / dark oak / stone
    cabinets (birch — free default) and 5 pick markers are on sale and applied in the app (PR #209; prompts marked in
    #207). Status: waiting for owner's images only for the 3 share-card frames (and album stickers later).
  - B9.6e server: album — sticker defs, packs (≥ 1 new while incomplete), `user_stickers`, trades between friends
    (1:1 duplicates, both confirm, friend ≥ 7 days, ≤ 5/day), gifts to a friend's profile, album trophy.
  - B9.6f app: album, packs, trades, gifts in the friend profile.
  - Later: weekly tasks, season collection, reactions, mascot sounds.
  Open owner questions: album size/name, keep «Pro +100/month», gift = buy or give a duplicate.
### B2.5 — forest summary sheet (owner: Claude)
- Done — #195 merged 2026-12-02 (BLK-016: no community counts): type, age, area, «Зараз у сезоні в такому лісі»
  (edible species of this month for the forest), «Прогноз для цього місця».
### B3.5 — heatmap — REMOVED by the owner 2026-11-27 (ADR-010 §10.7)
- Do not start. PR #178 (server) and #179 (map layer) were closed unmerged.
### B8 — trips (owner: Claude)
- Status: needs owner scope confirmation before work (largest block).
### B3.0b — clean up unfinished photo uploads (owner: Codex)
- Goal: scheduled removal of Storage objects without a pick (ADR-002); SQL/Deno test. Owner started it with Codex.
  Status: stage 2 merged in PR #204 (`fdfd0fd`) and successfully deployed on 2026-12-04 in run #47336638378;
  production config remains `dry_run`. The server-only `dry_run|delete` config, per-object safety
  chain, 72 h abandoned-draft/orphan grace, 30 d deleted-pick grace, live-reference recheck immediately before
  removal and a hard maximum of 500 successful deletions per run. Account deletion also removes its collected
  `mushroom-photos` objects best-effort after the database deletion succeeds. Reports contain only aggregate counters.
  Next after merge: keep `dry_run` for one week and review per-kind counters; only the owner may then enable `delete`
  with a separate SQL decision (BLK-017). Earliest review point is 2026-12-11 after 12:46 UTC. No production delete
  mode was enabled by this task.
### B0.8 — integration run of real v1 handlers against a migrated DB in CI (owner: Codex)
- Goal: catch DB/handler mismatches like OPS-002 before merge (unit tests mock the limiter RPC).
- Status: done — PR #182 merged 2026-11-28 (taken by Claude after ~48 h untouched); green on every PR since. Separate workflow
  integration.yml (not yet gating deploy); move into test.yml once stable.

### Waiting for the owner (do not start)
- B6.3 RevenueCat / Pro and everything Pro-gated (B1.8, B2.10, B2.11 Pro part, B4.6, Pro limits, Pro region change).
- B1.4 phone sign-in, B1.5 Apple / IOS-001; B5.0 on-device model check and PERF-001 timings; B5.6 training
  photos decision; B0.6 staging (then B7.1 pentest, B7.5 restore drill, B7.6 load test — Codex); B7.3 Sentry
  account (then Codex); B2.15 calibration data; B7.7 after beta; WEB-001 (BLK-009).

## P2 — cleanup

### WEB-001 — remove Vercel, web-guardian and all HTML (owner: Claude)
- Done — #159 (web client, Vercel, legacy/, HTML) and #160 (old web API catalog/me/picks, deleted from Supabase by
  deploy) merged and deployed 2026-11-26. Owner disconnected Vercel. Catalog source data moved to data/catalog/.
### DOC-001 — reconcile docs/tasks/NEXT_TASK.md and BACKEND_PLAN statuses with code (owner: Claude)
- Status: done — PR #134 merged 2026-11-25; state reconciliation merged in PR #135. AUTH_FLOW rewritten
  from code (guest, auth matrix, onboarding steps, region
  change rules, upload URL, push, account deletion); DB_SCHEMA overview = 42 tables from migrations (Guardian
  v0 marked legacy); API/README auth and security sections; BACKEND_PLAN §1 marked as an audit snapshot.
  NEXT_TASK was already reconciled. Found SEC-008 while checking RLS.
- Residual closed by DOC-001b (PR #141): column sections for the 21 newer tables, generated from a fresh DB
  by `scripts/dev/local-db/describe_tables.py`.

### DOC-002 — DB_SCHEMA: tables added after 2026-11-25 (owner: Claude)
- Found in the scheduled run 2026-12-03 (no ready product task): 17 tables (quiz, referrals, point shares, pick
  confirmations, spores/shop chains, photo cleanup) and 8 `users` columns were missing from docs/DB_SCHEMA.md.
- Status: done — PR #210 (merged 2026-12-06); section generated from a fresh DB (88 migrations) by
  `describe_tables.py` (new groups added to the script).

### DOC-005 — OpenAPI and DB_SCHEMA: rewards endpoints and tables after 2026-12-06 (owner: Claude)
- Found in the scheduled run 2026-12-16 12:34 (no ready product task): `openapi/v1.yaml` missed `GET v1-me?cat=1|rewards=1`,
  `POST v1-me/cat-gift`, `POST v1-me/rewards/seen`, `POST v1-me/milestone`, `POST v1-quiz/certificate/reward`;
  DB_SCHEMA missed `milestone_events` and `users.rewards_seen_id` (63 tables now).
- Status: done — PR #305 (merged 2026-12-16). Schema section generated from a fresh DB (all migrations) by
  `describe_tables.py` (group extended).

### DOC-003 — API.md endpoint table: endpoints added after 2026-11-25 (owner: Claude)
- Found in the scheduled run 2026-12-03 20:34: `docs/API.md` table missed v1-friends (+invite, push), v1-quiz,
  v1-shop, v1-guardian, `v1-me?spores=1|trophies=1`, pick edit/delete/shares, analysis feedback/push/areas (all were
  already in openapi/v1.yaml). Status: done — PR #211 (merged 2026-12-06). Follow-up (DOC-004, 2026-12-06): map point
  `shared_from_label` / `marker_item` and `v1-me` `equipped` described.

### AUT-001 — Codex scheduled workflow (codex-autonomy.yml)
- Status: paused_owner_choice — on 2026-11-22 the owner explicitly chose interactive Codex use only, with
  no Codex API. Do not merge/activate `codex/aut-001-five-hour-cycle`; see BLK-005.
