# Quality baseline

Date: 2026-11-22
Baseline: c8f12f5e075bbc47ed78da17af1acaf87a1a3216

## Test inventory

- Deno test declarations: 666
- Flutter test declarations: 305 across 41 test files
- SQL/RLS scripts: 13
- Edge Function directories: 38
- SQL migrations: 61

Counts describe test assets. They do not imply execution or coverage percentage.

## Executed checks

| Check | Result | Evidence |
|---|---|---|
| Guardian service auth unit test | Pass, 4/4 | Missing, malformed, missing-server-key, and valid-token cases |
| Service auth type check | Pass | Deno check on the new local-only helper |
| Web Guardian unit tests | Pass, 16/16 | Vitest |
| Web Guardian production build | Pass | Next.js compiled, type checked, and generated 13 routes |
| Root npm test | Fail by repository configuration | Root script intentionally reports no test specified |
| Full Deno strict check | Blocked | deno.land CONNECT denied |
| Full Deno unit suite | Blocked | deno.land and jsr.io CONNECT denied |
| Flutter analyze | Blocked | Dart SDK artifact host denied |
| Flutter tests | Blocked | Dart SDK artifact host denied |
| Android release APK | Blocked | Flutter SDK unavailable |
| Fresh migrations and SQL/RLS tests | Blocked | Docker image storage exhaustion |
| iOS build | Not available | No iOS target or macOS environment |

## Verified baseline — 2026-11-22, Claude runtime, main 50f93ec

| Check | Command | Result |
|---|---|---|
| Flutter analyze | `cd flutter_client && flutter analyze` (Flutter 3.47.9) | Pass, no issues |
| Flutter tests | `flutter test` | Pass, 309 tests |
| Deno unit suite | `deno test --allow-all --import-map=scripts/agent/deno_import_map.json --node-modules-dir=none --no-check supabase/tests/` | Pass, 637 passed / 0 failed |
| Deno strict check, all deployed entrypoints | `deno check … supabase/functions/*/index.ts` | **Fail, 33 errors** (legacy only: guardian-demo-create 25, legacy Guardian notifications 7 + guardian-notify, legacy forecast 2) — advisory in CI |
| Fresh migrations | `scripts/dev/local-db/run.sh` (PostgreSQL 16 + PostGIS 3.4 + pg_cron, no Docker) | Pass, 61/61 |
| SQL/RLS tests | same script | Pass, 13/13 |
| GitHub Actions on main | Tests workflow, run 44974082299 | Success (incl. migrations job) |
| Android release APK | android.yml in CI | Not re-run locally (CI artifact «android-latest» exists) |
| iOS | — | Not available (no target, no macOS) |

After PR #109: 62 migrations, 14 SQL tests (new security_definer_privileges.sql), all pass.
After PR #111 (independent of #109): 62 migrations, 15 SQL tests (new retired_guardian_v0.sql); Deno
579 passed / 0 failed with the CI command; full deno check 0 errors and blocking in CI.

## SEC-003 verification — 2026-11-22, Codex runtime, branch `codex/sec-003-rate-limit-fail-closed`

| Check | Result |
|---|---|
| `deno test --allow-all --node-modules-dir=none --no-check supabase/tests/rate-limit.test.ts` | Pass, 7/7 |
| `deno check` for shared rate limiter, v1 HTTP layer, regions, catalog and regression test | Pass |
| `deno lint --rules-exclude=no-import-prefix` for all six changed TypeScript files | Pass |
| `deno check supabase/functions/picks/index.ts` | Blocked before checking by denied `jsr.io` access for the existing `djwt` dependency; CI remains authoritative |
| `git diff --check` | Pass |

The regression coverage includes PostgREST array results, 429 decisions, resolved and rejected RPC
failures, malformed counter data, absence of the non-atomic fallback, and retryable 503 responses.

## SEC-004 verification — 2026-11-22, Codex runtime, branch `codex/sec-004-edge-jwt-matrix`

| Check | Result |
|---|---|
| `node --test scripts/ci/check-edge-auth-matrix.test.mjs` | Pass, 4/4 negative/positive tests |
| `node scripts/ci/check-edge-auth-matrix.mjs` | Pass: 17 deployed functions, 7 explicit JWT bypasses |
| YAML parse for deploy, test and smoke workflows | Pass |
| Supabase CLI config load | Parsed function config; then stopped as expected because the local Supabase container is not running |
| Production gateway smoke | Not run; added to manual smoke workflow for post-merge/deploy verification (BLK-007) |
| `git diff --check` | Pass |

The CI guard fails for an unclassified directory, a stale matrix entry, an unsupported auth class, config
drift, or a user/service function with gateway JWT verification disabled. Existing Deno handler tests cover
missing/invalid user tokens, exact service-role checks and webhook-secret rejection; blocking CI reruns them.

## SEC-006 verification — 2026-11-22, Codex runtime, branch `codex/sec-006-private-data-idor-tests`

| Check | Result |
|---|---|
| PostgreSQL 16 bootstrap + `20260912000012_storage_picks.sql` + `rls_storage_picks.sql` | Pass: owner isolation, foreign/server-only write denial and anon denial |
| Targeted picks/Guardian/friends/trophies Deno tests | Blocked before execution: configured `jsr.io` registry manifest could not be loaded in this runtime |
| Full `supabase db start` migration suite | Blocked locally: `public.ecr.aws` returned 403; the exact Docker Hub mirror exceeded the rootless VFS extraction quota |
| `git diff --check` | Pass |

The new SQL script is the missing storage-policy boundary test. The existing handler and RLS files cover the
other SEC-006 domains; blocking PR CI remains authoritative for the full 63-migration / 16-SQL-script run
and the complete Deno regression suite.

## AND-001 verification — 2026-11-22, Codex runtime, branch `codex/and-001-store-release-signing`

| Check | Result |
|---|---|
| `node --test scripts/ci/check-android-signing.test.mjs` | Pass, 6/6 |
| `node scripts/ci/check-android-signing.mjs` | Pass: test APK isolated; all four store secrets required |
| Existing Edge auth guard | Pass, 4/4 tests and 17-function matrix |
| YAML parse for `android.yml`, `android-store.yml`, `test.yml` | Pass |
| Bash syntax for every `run` block in the three workflows | Pass |
| `git diff --check` | Pass |
| Flutter/Gradle configuration and Android build | Blocked locally: the restored Flutter checkout lacks its Dart SDK and `storage.googleapis.com` returns 403; PR Android CI remains authoritative |

Negative tests prove that automatic store triggers, store secrets in the test workflow, a disabled Gradle
guard, empty signing inputs and partial Gradle signing configuration are rejected. The manual store workflow
uploads an AAB for owner review only; it never publishes to Google Play.

## QA-003 verification — 2026-11-22, Codex runtime, branch `codex/qa-003-openapi-model-contract`

| Check | Result |
|---|---|
| `node --test scripts/ci/check-flutter-openapi-models.test.mjs` | Pass, 5/5 positive and negative tests |
| `node scripts/ci/check-flutter-openapi-models.mjs` | Pass, 18 core model bindings checked |
| Existing Android signing guard | Pass, 6/6 tests and repository check |
| Existing Edge auth guard | Pass, 4/4 tests and 17-function matrix |
| PyYAML parse of `openapi/v1.yaml` and `test.yml` | Pass, OpenAPI 3.1.0 with 32 schemas; 3 workflow jobs |
| `git diff --check` | Pass |
| Flutter analyze/model tests | Not rerun locally: restored Flutter SDK lacks Dart artifacts; blocking PR CI remains authoritative |

The guard checks two high-value top-level invariants: every required OpenAPI field is consumed by its bound
Flutter model, and every top-level JSON key consumed by that model is documented. It deliberately does not
claim full nested type, enum or nullability equivalence. The initial red run exposed real analysis weather
contract drift before `openapi/v1.yaml` was aligned with the implemented server and Flutter client.

## CI-001 verification — 2026-11-22, Codex runtime, branch `codex/ci-001-workflow-permissions`

| Check | Result |
|---|---|
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 7/7 positive and negative tests |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 17 explicit workflows, 4 reviewed write-scoped |
| PyYAML parse of deploy, smoke and test workflows | Pass |
| Bash syntax for all `run` blocks in those workflows | Pass, 26/26 blocks |
| Existing OpenAPI, Android signing and Edge auth guards | Pass, 5/5 + 6/6 + 4/4 |
| `git diff --check` | Pass |
| Production smoke/deploy | Not run; agent branches must not mutate or probe production |

The guard rejects missing top-level permissions, unreviewed write scopes, deploy/smoke repository writes,
unmasked dynamic credentials and production secrets inherited by third-party action steps. This verifies
repository configuration, not the unobservable repository-default permission setting or a live deployment.

## CI-002 verification — 2026-11-25, Codex runtime, branch `codex/ci-002-data-workflows`

| Check | Result |
|---|---|
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 11/11 combined CI-002 and OPS-001 positive/negative tests |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 17 explicit workflows, 4 reviewed top-level write scopes |
| `actionlint` v1.7.12 | Pass, all repository workflows |
| Forest generator tests and type checks | Pass, 11/11 tests; `build_all.ts` and `build_region.ts` checked |
| Trails generator tests and type checks | Pass, 5/5 tests; `build_region.ts` and `regions_config.ts` checked |
| Forest-type Python compile check | Pass, `s2_leaf_type.py` and `zonal.py` |
| `git diff --check` | Pass |
| Scheduled/manual data builds and release publication | Not run; this branch must not publish or mutate production data |

The data workflows keep fast checks available to every PR, while secret-dependent, production-API and
large-download jobs are limited to schedules and manual runs. Release writes
are separated from the forests and forest-type build jobs, and Supabase credentials are no longer inherited
at workflow scope. Fast artifact smoke steps exercise artifact action upgrades without downloading the
Ukraine OSM extract.

## Coverage assessment

The repository has broad unit coverage for domain calculations, API handlers, Flutter repositories, routing, safety, map, forecast, catalog, recognition, profile, friends, and Guardian logic. Current gaps are more important than raw test counts:

- deployed gateway behavior cannot be verified before merge without a staging Supabase project
- UI rendering across text scale and compact screens is unverified
- Android release and iOS builds are unverified
- end-to-end auth, location permission, offline queue, and notification delivery need environment-backed tests

## Next quality gate

- PR #113 still needs the post-deploy gateway smoke test when staging is available.
- CI-001 must pass blocking PR CI; no production workflow is triggered by this branch.
- QA-003 is merged as PR #118 and its model guard is blocking.
- AND-001 is merged as PR #117; a real-key manual AAB build remains an owner step.
- UI-001 is merged as PR #115; device-level accessibility remains under BLK-010.
- Record test counts, failures, skips and artifacts per run in PROGRESS.md; never report a partial run as green.

## OPS-001 verification — 2026-11-24, Codex runtime

| Check | Result |
|---|---|
| `node --test scripts/ci/run-wave-alerts.test.mjs` | Pass, 8/8: headers, fail-closed config/key lookup, safe diagnostics, command-injection rejection and response validation |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 8/8 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 17 explicit workflows, four reviewed write-scoped |
| Node syntax + workflow YAML parse | Pass |
| Guard against the pre-fix `main` workflow | Expected failure: guarded runner/project-ref requirements absent |
| `git diff --check` | Pass |
| Live scheduled invocation | Not run: it would call production and is outside an agent branch |

The PR CI must rerun the full Deno, Flutter and migration gates. After merge, the next scheduled or explicitly
owner-authorized manual run must confirm the live Edge Function returns a valid count payload.

### OPS-001c gateway interception follow-up — 2026-12-02, Codex runtime

Scheduled runs `46467511974` and `46774008202` still returned a bare HTTP 401 after PR #193 deployed
successfully. The deployed handler returns the allowlisted `unauthorized` code for missing or arbitrary
credentials, while the scheduled `sb_secret_*` request was rejected before that response shape. The runner
now carries the masked server key only in `x-mr-server-key`; `v1-wave-alerts` verifies that header before any
database work and rejects bearer-only and `apikey`-only requests.

| Check | Result |
|---|---|
| Pre-fix Node regression | Expected failure, 2/9 failed because the runner still used `apikey` |
| Pre-fix Deno regression | Expected failure, 3/4 failed because the handler still read `apikey` |
| `node --test scripts/ci/*.test.mjs` | Pass, 35/35 |
| Full Deno unit suite | Pass, 579/579 |
| Full Deno type check (all deployed functions, tests and shared code) | Pass |
| Edge auth matrix / workflow permissions guards | Pass: 15 functions, 6 JWT bypasses; 18 workflows, 4 reviewed write-scoped |
| `git diff --check` | Pass |
| Live successful invocation | Pending owner-approved merge/deploy; no alert dispatch was triggered from the branch |

## SEC-007 verification — 2026-11-25, Codex runtime, PR #130

| Check | Result |
|---|---|
| Two-transaction regression on unfixed trigger (`d3be70d`, run `45656240950`) | Expected failure: both ledger rows committed but the new concurrency step exited 1 |
| Fresh migrations + all SQL/RLS tests after fix (`bcbd721`, run `45682938812`) | Pass |
| `Rating ledger concurrency` after fix | Pass: two concurrent events produce rating 2 |
| Deno unit tests and both type-check gates | Pass |
| Security workflow | Pass |
| Workflow-permission tests and repository guard (local) | Pass, 11/11; 17 workflows, 4 reviewed write scopes |
| `bash -n scripts/ci/check-rating-ledger-concurrency.sh` | Pass |
| `git diff --check` | Pass |
| Production migration/deploy | Not run; owner-controlled merge only |

The regression uses separate PostgreSQL sessions and waits until the first transaction has inserted its event
and holds the user row before starting the second. This verifies the database boundary directly rather than
mocking trigger behavior.

## CI-003 verification — 2026-11-25, Codex runtime, PR #133

| Check | Result |
|---|---|
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 11/11 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 17 explicit workflows, 4 reviewed write-scoped |
| Workflow YAML structure and exact artifact majors | Pass: upload v7, download v8, ID-based bounded retry |
| Push run `45688868324` artifact round trip | Pass in 7 s; first download and byte comparison passed |
| PR run `45688881322` artifact round trip | Pass in 12 s; bounded retry handled Artifact API consistency lag, byte comparison passed |
| Deno unit tests, Flutter analyze/tests and fresh migrations (both final runs) | Pass |
| Gitleaks (both final runs) | Pass |
| `git diff --check` | Pass |
| Production/deployment | Not run; the smoke job has no secrets or production access |

The earlier failing PR runs were retained as evidence: upload finalized successfully, but immediate lookup by
both name and immutable ID could transiently report `Artifact not found`. The final gate retries only once
after five seconds and still fails closed if the artifact cannot be downloaded or its payload differs.

### CI-003 post-merge Dependabot validation

| PR | Scope | Final result against `be5d0dc` |
|---|---|---|
| #3 | 23 × `actions/checkout@v7` | Clean/mergeable; 19 passed, 8 expected skips, 0 failures/pending |
| #22 | 5 × `actions/download-artifact@v8` | Clean/mergeable; 17 passed, 6 expected skips, 0 failures/pending |
| #23 | 11 × `actions/upload-artifact@v7` | Clean/mergeable; 19 passed, 8 expected skips, 0 failures/pending |

All three PRs passed the blocking artifact byte round trip. The checkout PR additionally exercised every
fast data check and both Android builds. The skipped jobs are production publication or heavy data generation
intentionally excluded from dependency pull requests; their scheduled/manual semantics were not weakened.

## UI-005 verification — 2026-11-27, Codex runtime, PR #174

| Check | Result |
|---|---|
| `flutter analyze` | Pass, no issues |
| `flutter test` | Pass, 429/429 |
| Basemap style + region camera focused tests | Pass, 12/12 |
| Backdrop geometry regression | Six decorations; every coordinate outside the region |
| Camera regression | `regionPadding` and `fitRegion` unchanged |
| `git diff --check` | Pass |
| Device screenshot | Pending: MapLibre native platform view is unavailable in unit tests |

The decorative layer uses only bundled offline assets, has no hit target, is below the region border and
functional overlays, and disappears above zoom 9.5. Failure to decode a decorative asset is isolated and
does not block map loading or expose coordinates.

### UI-005 physical-device follow-up — 2026-11-27, PR #176

The owner installed the APK built after #174 and confirmed that the backdrop was not visible. The first
implementation relied on offline basemap detail outside the Home Region, but those tiles did not provide
the expected texture; its symbol layer could also lose mushroom icons to MapLibre collision placement.

| Check | Result |
|---|---|
| `flutter analyze` | Pass, no issues |
| `flutter test` | Pass, 430/430 |
| Basemap style + region camera focused tests | Pass, 13/13 |
| Generated PNG regression | Pass: 768×768, under 512 KiB, transparent region centre, opaque backdrop outside |
| Camera regression | `regionPadding`, `fitRegion` and the map viewport remain unchanged |
| `git diff --check` | Pass |
| Physical-device verification of #176 | Backdrop visible; panning exposed oversized sparse fragments → #184 |

The replacement is a bundled offline SVG rendered once per style load to a roughly 2.3 MiB raw GPU
texture. A Web Mercator cutout preserves the live map inside the exact region geometry; the raster has no
hit target, stays below functional overlays and is not shown above zoom 9.5. Decoding failure falls back to
the existing sage mask without blocking the map.

### UI-005 panning follow-up — 2026-11-28, PR #184

Physical-device screenshots of #176 confirmed the raster was visible but also exposed its remaining design
fault: a single finite image revealed large, sparse composition fragments as the map moved. PR #184 replaces
that image source with a MapLibre `fill-pattern` on the existing outside-region mask, so the quiet forest
texture covers every panned extent without changing the Home Region geometry.

| Check | Result |
|---|---|
| `flutter analyze` | Pass, no issues |
| `flutter test` | Pass, 439/439 |
| Basemap style + region camera focused tests | Pass, 13/13 |
| Generated pattern regression | Pass: 512×512 power-of-two PNG, under 256 KiB, non-flat color sample |
| Camera regression | `regionPadding`, `fitRegion` and the map viewport remain unchanged |
| `git diff --check` | Pass |
| Physical-device verification of #184 | Pending CI APK |

The repeatable pattern uses about 1 MiB of raw GPU texture memory, has no hit target, remains below the
region border and functional overlays, and disappears above zoom 9.5. The fallback mask still loads if
SVG decoding or image registration fails.

### UI-005 detail enrichment — 2026-11-28, PR #189

After #184 merged, the owner requested a richer but still subordinate forest-map scene. The first #189
vector draft was rejected as abstract spots and lines. The owner then approved a preview with clearly
illustrated mixed groves, meadows, river, reed-lined lakes, trail, flowers and mushrooms. The optimized
512×512 PNG is explicitly decorative and does not represent real hydrography or navigation data.

| Check | Result |
|---|---|
| `flutter analyze` | Pass, no issues |
| `flutter test` | Pass, 452/452 |
| Basemap style + region camera focused tests | Pass, 14/14 |
| Backdrop content regression | Pass: water, forest and warm-accent pixel thresholds |
| Bundled pattern regression | Pass: 512×512 power-of-two indexed PNG, 172,147 bytes, non-flat color sample |
| Repetition inspection | Pass: approved texture inspected as a 2×2 desktop raster |
| Camera/layer behavior | Unchanged from #184 |
| `git diff --check` | Pass |

Directly loading the optimized PNG removes runtime SVG rasterization. The pattern keeps the same 512×512
raster allocation (about 1 MiB raw GPU memory), opacity hierarchy, non-interactive layer, zoom cutoff and
sage fallback. Physical-device verification remains required for the native MapLibre composition.

### UI-005 palette/performance follow-up — 2026-11-29, PR #191

Owner testing of merged #189 found that the backdrop and functional map still read as separate visual
surfaces and that the Map tab lagged. PR #191 keeps the approved recognizable illustration but moves its
elements into a fixed palette derived from the basemap's off-white land, effective forest greens, blue-grey
water and warm path accents. The owner rejected the initial muted/low-opacity revision as fogging rather than
recoloring; the corrected asset uses full opacity and tests every actual pixel against the palette.

| Check | Result |
|---|---|
| `flutter analyze` | Pass, no issues |
| `flutter test` | Pass, 452/452 |
| Focused backdrop/basemap tests | Pass, 9/9 |
| Bundled pattern regression | Pass: 256×256 power-of-two indexed PNG, 26,596 bytes |
| Palette regression | Pass: all pixels belong to the fixed 27-color basemap set |
| Opacity regression | Pass: 1.0; no translucent white veil |
| Logical repeat | Unchanged: 256 raster px / 0.5 pixel ratio = 512 logical px |
| Decoded texture budget | 1,048,576 → 262,144 RGBA bytes (-75%) |
| Source asset size | 172,147 → 26,596 bytes (-84.6%) |
| `git diff --check` | Pass |
| Local APK build | Not run: Android SDK unavailable; GitHub Android CI required |

Asset bytes are cached for style reloads, and visual hierarchy is carried by the palette rather than opacity. Camera fitting,
region geometry, layer ordering and the zoom cutoff are unchanged. These are measured background-specific
cost reductions; only physical-device frame profiling can confirm their effect on total Map-tab jank.

### B3.0b guarded photo deletion — 2026-12-02

Stage 2 adds deletion capability behind a service-only configuration that remains `dry_run` by default. The cleanup
chain uses exact allowlisted object paths, age/reference/owner checks, an immediate live-reference recheck, a hard
500-success cap and aggregate-only reporting. Account deletion performs best-effort photo removal only after its
database deletion succeeds.

| Check | Result |
|---|---|
| Focused cleanup + account-deletion Deno tests | Pass, 43/43 |
| Full Deno test suite | Pass, 606/606 |
| Full Edge Function + test type-check | Pass |
| Mutation: remove final live-reference recheck | Expected fail in race regression; guard restored |
| Fresh DB + all SQL/RLS regressions | Pass in PR #204 CI; runtime config access verified SELECT-only |
| Real v1 handlers against migrated DB | Pass in PR #204 CI |
| `git diff --check` | Pass |

No production deployment or Storage deletion was performed. Post-merge operation remains one week of `dry_run`
observation before a separate owner decision about enabling `delete`.

### OPS-003 wave-alert credential compatibility — 2026-12-06

The scheduled runner can observe a new `default` secret in the Management API before the deployed Edge runtime
accepts that same value through `SUPABASE_SECRET_KEYS`. The compatibility path remains fail-closed: the new secret
is always attempted first, and exactly one validated legacy `service_role` candidate is attempted only when
`v1-wave-alerts` itself returns its allowlisted `401 unauthorized` response.

| Check | Result |
|---|---|
| Pre-fix regression | Expected failure: handler rejection stopped before the legacy candidate |
| `node --test scripts/ci/run-wave-alerts.test.mjs` | Pass, 11/11 |
| `node --test scripts/ci/*.test.mjs` | Pass, 40/40 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| `node --check scripts/ci/run-wave-alerts.mjs` | Pass |
| `git diff --check` | Pass |
| Deno / Flutter locally | Not run: toolchains unavailable in this workspace |
| PR #213 blocking CI | Pass: Deno, Flutter analyze/tests, fresh migrations, real-handler integration, Gitleaks, dependency security, artifact round trip |
| Live scheduled invocation | Not run: production calls remain an owner/post-merge verification step |

The negative regression confirms that a gateway `invalid_api_key`, non-JSON response or non-auth failure does not
trigger credential fallback. Both candidates are masked before any invocation and never enter logs, URLs or bodies.

### OPS-003d GitHub OIDC invocation — 2026-12-07, PR #221

The first scheduled run after #213 still failed because the Management API exposed only one invocation candidate and
the Edge runtime rejected it. PR #221 removes that catalog dependency for Wave alerts: the runner requests a
short-lived GitHub Actions OIDC token and the function validates its signature and exact workflow identity.

| Check | Result |
|---|---|
| Regression-first Node runner tests | Expected fail before implementation: 7/7 rejected the old Management API flow |
| Focused OIDC + handler Deno tests | Pass, 9/9 |
| `node --test scripts/ci/*.test.mjs` | Pass, 43/43 |
| Full Deno test suite | Pass, 627/627 |
| Full Edge Function + test type-check | Pass |
| Workflow permission policy | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| `deno audit --lock=deno.lock` | Pass: no known vulnerabilities |
| `git diff --check origin/main...HEAD` | Pass |
| Live invocation | Not run: production calls require the owner/post-merge verification |

Tests cover token issuance, trusted-host enforcement, JWT masking, safe failure output, exact-claim rejection and
the handler's OIDC path. The existing server-key path is also retained in handler tests for internal callers.

### QA-004 shifted-clock Deno diagnostics — 2026-12-07, PR #224

The Deno unit job now exercises the full suite under three future clock offsets through Ubuntu `faketime`. This is
diagnostic and intentionally non-blocking while CI history is accumulated. The shell loop records a failure but
continues through every offset; Flutter is excluded because `flutter_tester` hangs under libfaketime.

| Check | Result |
|---|---|
| Regression-first workflow contract | Expected fail before implementation: 2 tests reported the missing step |
| Workflow policy + mutations | Pass, 21/21; blocking mode, missing `+193d` and early exit are rejected |
| `node --test scripts/ci/*.test.mjs` | Pass, 47/47 |
| Ordinary Deno suite | Pass, 627/627 |
| Deno with `+18d` | Pass, 627/627 |
| Deno with `+42d` | Pass, 627/627 |
| Deno with `+193d` | Pass, 627/627 |
| GitHub-hosted shifted step | Pass in both push and pull-request unit jobs; 627/627 at every offset |
| Full Edge Function + test type-check | Pass |
| Workflow YAML parse / `git diff --check` | Pass |

The local environment did not allow system package installation, so the Ubuntu packages were extracted unprivileged
and the same libfaketime library was preloaded directly. PR CI then validated the actual hosted
`sudo apt-get install faketime` and wrapper command in both workflow events.

### CI-003b repository-wide artifact action majors — 2026-12-10

The Node 24 artifact round trip from CI-003 has stayed green on `main`, while the December 9 Basemap run still
reported Node 20 compatibility warnings for its legacy artifact step. All remaining workflow references now use
`actions/upload-artifact@v7` and `actions/download-artifact@v8`; the repository policy fails closed if either action
is later downgraded to another major.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: repository check rejected `android-store.yml` `upload-artifact@v4`; 24/25 tests passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 25/25 |
| `node --test scripts/ci/*.test.mjs` | Pass, 51/51 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Artifact action inventory | Pass: 11 upload references on v7, 5 download references on v8 |
| Upstream action metadata | Verified used inputs exist; both selected majors declare the Node 24 runtime |
| `actionlint` | Not run: executable is not installed in this environment; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No workflow was dispatched, no release was published and no production secret or permission scope changed.

### DEP-001 root production dependency refresh — 2026-12-10

The root data/import scripts now use reviewed releases older than seven days: `@supabase/supabase-js` 2.120.0,
`dotenv` 18.0.10 and `sharp` 0.35.6. The Supabase changelog contains no relevant breaking change between 2.118.0
and 2.120.0; Node 24 and TypeScript 5 satisfy the announced runtime/toolchain requirements. Unused web-only
`@supabase/server` and `@supabase/ssr` dependencies were removed after a repository-wide import search.

| Check | Result |
|---|---|
| Regression before dependency changes | Expected fail: version baseline and unused-package guard failed; 3/5 smoke tests passed |
| `npm ci --ignore-scripts` | Pass, deterministic install from the updated lockfile |
| `node --test scripts/ci/check-root-dependencies.test.mjs` | Pass, 5/5 (Supabase initialization, dotenv parse, sharp PNG encode included) |
| `node --test scripts/ci/*.test.mjs` | Pass, 56/56 |
| `npm audit --omit=dev` | Pass, 0 known vulnerabilities |
| `npm audit signatures` | Pass, 77 verified registry signatures and 15 verified attestations |
| Production lockfile inventory | 103 package entries, down from 109; 6 removed and 0 added |
| Full Deno type-check | Pass with checksum-verified official Deno 2.9.9 temporary binary |
| Full Deno test suite | Pass, 627/627 |

No API, database, Storage, secret, deployment or production configuration changed. Agent-state BACKLOG/PROGRESS
updates were initially deferred while Claude PR #233 edited both files; they are reconciled in CI-004a below after
#233 merged.

### CI-004a repository-wide checkout action major — 2026-12-10, PR #236

All current workflow checkout sites now use `actions/checkout@v7`. Upstream metadata declares Node 24, retains the
inputs used by this repository and is signed. The v7 fail-closed behavior for fork code does not alter this repository:
there are no `pull_request_target` or `workflow_run` triggers.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: repository check rejected `ai-model.yml` `checkout@v4`; 26/27 tests passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 27/27 |
| `node --test scripts/ci/*.test.mjs` | Pass, 58/58 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Checkout action inventory | Pass: 25 references in 17 workflows, all on v7 |
| Workflow YAML parse | Pass, 18/18 |
| Upstream action metadata | Signed v7 commit; `runs.using: node24`; used inputs verified |
| Trigger compatibility | Pass: no `pull_request_target` or `workflow_run` |
| `actionlint` | Not run: executable is not installed; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No workflow was manually dispatched, and no permission, secret, deployment, release, API, database or production
configuration changed. Flutter/map work assigned to Claude was not modified.

### CI-004b cache action family — 2026-12-10, PR #239

All production cache sites now use `actions/cache@v5` / `actions/cache/restore@v5`. The signed upstream v5 commit
declares Node 24, preserves the repository's used inputs and requires runner 2.327.1; every target here is a
GitHub-hosted `ubuntu-latest` job. A same-repository PR smoke chain validates the real post-save and restore-only
paths without imposing cache-write requirements on fork PRs.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: three legacy Basemap cache references rejected; 29/30 tests passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 30/30 |
| `node --test scripts/ci/*.test.mjs` | Pass, 61/61 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Cache action inventory | Pass: 9 references including smoke jobs, all on v5 |
| Workflow YAML parse | Pass, 18/18 |
| Runner compatibility | Pass: no self-hosted runners; upstream minimum 2.327.1 |
| Hosted cache save→restore | Pass in PR #239: save 6 s, restore + payload verification 4 s |
| Current PR checks | Pass: 19 successful, 8 expected skips, 0 failed/pending |
| `actionlint` | Not run: executable is not installed; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No production or data workflow was manually dispatched. Cache keys and paths, permissions, secrets, deployments,
releases, API, database and B3.0b production mode were not changed.

### CI-004c setup-python action major — 2026-12-10, PR #241

All eight setup-python sites now use v6. The signed upstream release declares Node 24 and preserves the only input
used here (`python-version: 3.12`). Its documented runner minimum is 2.327.1; every repository workflow uses
GitHub-hosted runners. Existing blocking Python jobs provide the hosted compatibility signal without a duplicate
smoke workflow.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: `ai-model.yml` `setup-python@v5` rejected; 31/32 tests passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 32/32 |
| `node --test scripts/ci/*.test.mjs` | Pass, 63/63 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| setup-python inventory | Pass: 8 references in 7 workflows, all on v6 |
| Workflow YAML parse | Pass, 18/18 |
| Runner compatibility | Pass: no self-hosted runners; upstream minimum 2.327.1 |
| Hosted Python 3.12 jobs | Pass in PR #241: Forest type validation and both unit runs completed with v6 |
| Current PR checks | Pass: 18 successful, 7 expected skips, 0 failed/pending |
| `actionlint` | Not run: executable is not installed; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No production or data workflow was manually dispatched. Python version, permissions, secrets, deployments, releases,
API, database and B3.0b production mode were not changed; Claude-owned Flutter/map files were untouched.

### CI-004d active setup-node action major — 2026-12-10, PR #243

The blocking dependency-security job now uses setup-node v6 with unchanged Node 24 and explicit npm caching. The
signed upstream release declares Node 24 and requires runner 2.327.1; this repository uses GitHub-hosted runners.
The manual AI autonomy workflow is deliberately excluded and remains owner-gated rather than being silently changed.

| Check | Result |
|---|---|
| Regression before workflow change | Expected fail: active `test.yml` `setup-node@v4` rejected; 34/35 tests passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 35/35 |
| `node --test scripts/ci/*.test.mjs` | Pass, 66/66 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Active setup-node inventory | Pass: Tests on v6; autonomy v4 recorded as owner-gated |
| Workflow YAML parse | Pass, 18/18 |
| Compatibility checks | Pass: no self-hosted runners; no removed `always-auth` input; explicit npm cache retained |
| Hosted dependency-security jobs | Pass in PR #243 with setup-node v6: push 11 s, pull request 25 s |
| Current PR checks | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| `actionlint` | Not run: executable is not installed; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No autonomous, production or data workflow was manually run or otherwise enabled. Permissions, secrets, deployments,
releases, API, database and B3.0b production mode were not changed.

### CI-004e setup-java action major — 2026-12-11, PR #244

All three setup-java sites now use v6. The signed upstream v6 commit declares Node 24; current workflow inputs use
supported Temurin distributions and JDK 21/25. Explicit `problem-matcher: true` preserves compiler annotations after
the v6.3 default changed to opt-in. All jobs run on GitHub-hosted runners.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: `android-store.yml` `setup-java@v4` rejected; 36/37 passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 37/37 |
| `node --test scripts/ci/*.test.mjs` | Pass, 68/68 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| setup-java inventory | Pass: 3 references in 3 workflows, all on v6 |
| Workflow YAML parse | Pass, 18/18 |
| Compatibility checks | Pass: Temurin only; no removed Adopt distribution; no self-hosted runners |
| Hosted Android test APK | Pass in PR #244 with setup-java v6: full job 9m39s, including artifact and cache post-step |
| Hosted Basemap | Intentionally skipped on PRs; JDK 25/toolchain policy remains blocking |
| Current PR checks | Pass: 16 successful, 4 expected skips, 0 failed/pending |
| `npm test` | Existing empty placeholder fails with `Error: no test specified`; actual CI tests passed above |
| `actionlint` | Not run: executable is not installed; hosted Actions remains authoritative |
| `git diff --check` | Pass |

No workflow was manually dispatched. JDK versions, Gradle cache paths, permissions, secrets, deployments, releases,
API, database, B3.0b production mode and Claude-owned Flutter/map files were not changed.

### CI-004f Supabase setup action major — 2026-12-11, PR #249

All three `supabase/setup-cli` sites now use action v3. The CLI itself stays pinned to `2.1.4`: CLI v3 changes
remote/local targeting, hosted mutation confirmation and rejects the repository's current `[inbucket]` config, so
that migration remains a separate task. The signed setup action v3 commit is composite and pins Node 24 action
dependencies; its documented exact-version support covers CLI 2.1.4.

| Check | Result |
|---|---|
| Regression before workflow changes | Expected fail: `deploy.yml` `setup-cli@v1` rejected; 39/40 passed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 40/40 |
| `node --test scripts/ci/*.test.mjs` | Pass, 71/71 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| setup-cli inventory | Pass: 3 references, all action v3 with CLI exactly 2.1.4 |
| Workflow YAML parse | Pass, 18/18 |
| Hosted fresh migrations | Pass twice with setup-cli v3 / CLI 2.1.4: 1m27s and 1m41s |
| Hosted real-handler integration | Pass with setup-cli v3 / CLI 2.1.4: 2m28s |
| Current PR checks | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| `actionlint` | Not run: executable is not installed; hosted Actions validation passed |
| `git diff --check` | Pass |

The production deploy workflow was not run. Supabase schema/data, secrets, permissions, B3.0b mode and Claude-owned
files were not changed. BACKLOG/PROGRESS were intentionally left to the state reconciliation after overlapping
Claude PR #248.

### CI-004g Supabase setup guard boundaries — 2026-12-11, PR #253

The CI-004f guard previously allowed a later step beginning with `id` to provide the apparent CLI version for an
unpinned `supabase/setup-cli` step. It also rejected equivalent quoted `2.1.4` values. The validator now separates
steps at same-indent YAML list items and reads only `with.version` from the matching action step. It accepts plain,
single-quoted and double-quoted fixed values and supports steps whose `name` precedes `uses`.

| Check | Result |
|---|---|
| Regression before fix | Expected fail: 2/4 focused tests passed; false pass and false alarm both reproduced |
| Focused Supabase CLI policy tests | Pass, 6/6 |
| `node --test scripts/ci/*.test.mjs` | Pass, 75/75 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on implementation head `1721c21` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| `git diff --check` | Pass |

No workflow behaviour, action or CLI version, permission, secret, deployment, release, API, database or B3.0b mode
was changed. BACKLOG/PROGRESS remain untouched in this PR because open Claude PR #252 edits both files.

### CI-004h Android release action major — 2026-12-12, PR #260

The sole `softprops/action-gh-release` step now uses v3, whose current verified upstream commit declares the Node 24
Actions runtime. The existing main-only publish condition, job-scoped write permission and all release inputs remain
unchanged. A repository policy and mutation test prevent a legacy major from returning.

| Check | Result |
|---|---|
| Upstream qualification | Pass: v3 → verified commit `88b78393`; `runs.using: node24`; all six used inputs retained |
| Regression before workflow change | Expected fail: 45/46 policy tests; `android.yml` v2 rejected |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 46/46 |
| `node --test scripts/ci/*.test.mjs` | Pass, 77/77 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML; Ruby was unavailable locally |
| Runner compatibility | Pass: no self-hosted runners; all jobs use GitHub-hosted runners |
| Release action inventory | Pass: one reference, `softprops/action-gh-release@v3` |
| Hosted Android test APK on `ab2e23a` | Pass, 7m24s; release publish job skipped as required on PRs |
| Hosted PR checks on `ab2e23a` | Pass: 16 successful, 4 expected skips, 0 failed/pending |
| `git diff --check` | Pass |

The release step is intentionally not executed on pull requests. No workflow was dispatched, no GitHub Release was
created or modified, and no permission, secret, deployment, API, database or B3.0b setting changed.

### CI-004i Deno setup action guard — 2026-12-13

All seven active `denoland/setup-deno` references already use v2. The current v2.0.5 tag resolves to a verified
upstream commit and its action metadata declares the Node 24 runtime. A repository policy and mutation test now
prevent a legacy major from returning; workflow files themselves are unchanged.

| Check | Result |
|---|---|
| Upstream qualification | Pass: v2.0.5 → verified commit `22d081ff`; `runs.using: node24` |
| Setup Deno inventory | Pass: 7/7 references use `denoland/setup-deno@v2` |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 48/48 |
| `node --test scripts/ci/*.test.mjs` | Pass, 79/79 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on head `d1ea1ae` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| Post-merge checks on `5dc792e` | Pass: Tests, Security, real-v1 integration |
| `git diff --check` | Pass |

No workflow action, runtime selection, permission, secret, deployment, release, API, database or B3.0b setting was
changed. PR #265 merged as `5dc792e` on 2026-12-13.

### CI-004j autonomy setup-node action major — 2026-12-13, PR #267

With direct owner authorization, the previously exempt owner-gated workflow now uses the same reviewed
`actions/setup-node@v6` major as the blocking Tests workflow. The action runtime moves from Node 20 to Node 24 while
the configured Node 22 toolchain and npm cache remain unchanged. The workflow remains disabled unless the owner sets
`CODEX_AUTONOMY_ENABLED=true`; it was not enabled or dispatched by this task.

| Check | Result |
|---|---|
| Upstream qualification | Pass: v6 → verified commit `2499707` (v6.5.0); `runs.using: node24`; used inputs retained |
| Regression before fix | Expected fail: new autonomy mutation test reported `Missing expected exception` |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 48/48 |
| `node --test scripts/ci/*.test.mjs` | Pass, 79/79 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 4 reviewed write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| Setup Node inventory | Pass: 2/2 references use `actions/setup-node@v6` |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on `4b972fe` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| Post-merge checks on `a701c74` | Pass: Tests, Security and real-v1 integration |
| `git diff --check` | Pass |

No autonomy run, deploy or release was dispatched. Triggers, permissions, secrets, API, database, B3.0b mode and
Claude-owned Flutter/product files were not changed. PR #267 merged as `a701c74` on 2026-12-13.

### SEC-011 autonomy credential isolation — 2026-12-13, PR #270

The owner-gated workflow now separates untrusted maintenance from repository publication. The maintenance job is
read-only, cannot access `github.token`/`GH_TOKEN`, and hands a binary patch to a distinct publisher. The publisher
cannot access `OPENAI_API_KEY`, never executes generated code, scans the patch, and receives its write token only in
the two publication steps. Checkout credentials are not persisted in either job.

| Check | Result |
|---|---|
| Regression against old workflow | Expected fail: 49/52 focused policy tests passed; permission/isolation contracts failed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 53/53 |
| `node --test scripts/ci/*.test.mjs` | Pass, 84/84 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 3 reviewed top-level write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| Gitleaks v8.21.2 on generated patch | Pass, no leaks |
| Binary patch round trip | Pass: check/apply/index and exact file comparison in a clean minimal repository |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on `fefa3cb` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| Final rebased head `ab1f6d6` | Pass: 17 successful, 4 expected skips, 0 failed/pending; Android test APK included |
| Post-merge checks on `c3d13b4` | Pass: Tests, Security and real-v1 integration |
| `git diff --check` | Pass |

`CODEX_AUTONOMY_ENABLED` remains unchanged; the workflow was not dispatched. Its schedule and review-only PR purpose
remain intact. No deploy, release, production data, secret setting, Supabase/API/database, B3.0b, or product code was
changed.

### SEC-012 branch workflow credential isolation — 2026-12-14, PR #282

The AI model and Twin Photos workflows now keep repository code and generated commands in read-only jobs. Model
files and a scoped binary photo patch cross into distinct publishers as short-lived artifacts. Only the AI publisher
on `main` and the Twin Photos publisher for its source `claude/**` branch receive job-scoped `contents: write`; only
the final publish/push steps receive `GH_TOKEN`. The photo patch is scanned before push, and neither publisher runs
the generation scripts.

| Check | Result |
|---|---|
| Regression against old workflows | Expected fail: 55/59 focused policy tests passed; 4 permission/isolation contracts failed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 59/59 |
| `node --test scripts/ci/*.test.mjs` | Pass, 90/90 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 1 reviewed top-level write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on `237e96a` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| Post-merge AI model run `49293016007` | Pass: read-only build 3m53s; isolated main-only publisher 41s |
| Other post-merge checks on `a7545ae` | Pass: Tests, Security and real-handler integration |
| `git diff --check` | Pass |

No workflow was manually dispatched. The merge push normally triggered AI model validation because that workflow
file changed; its publisher updated the existing release only after the build succeeded. Twin Photos remained
excluded from `main`. No deployment, Supabase/API/database, production data, B3.0b or Flutter/product code changed.

### SEC-013 data publisher credential isolation — 2026-12-15, PR #289

Catalog, basemap and trails generation now runs without repository write permission or persisted checkout
credentials and transfers only generated artifacts to distinct main-only publishers. Publishers do not check out or
execute repository code and receive no Supabase secret. All secret-bearing basemap/trails/forests/forest-type jobs
are main-gated. The repository policy fails closed if these boundaries regress.

| Check | Result |
|---|---|
| Regression against old workflows | Expected fail: 61/65 focused policy tests passed; 4 isolation contracts failed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 65/65 |
| `node --test scripts/ci/*.test.mjs` | Pass, 96/96 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 0 top-level write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on `73e042a` | Pass: 19 successful, 9 expected skips, 0 failed/pending |
| Post-merge catalog run `49556567000` | Pass: read-only producer 2m32s; checkout-free publisher 17s |
| Other post-merge checks on `1490afe` | Pass: Tests, Security and real-handler integration |
| `git diff --check` | Pass |

No data workflow was manually dispatched. The merge push normally triggered Catalog photos because its workflow
file changed and updated the existing `catalog-photos` release after the producer completed. Basemap, trails,
forests and forest-type publication was not exercised against production; their next scheduled or owner-approved
run is the remaining live check. No deployment, Supabase/API/database/secret/B3.0b configuration or Flutter/product
code changed.

### SEC-014 privileged workflow ref isolation — 2026-12-15, PR #295

Supabase deploy, Android Store, production smoke and admin reset now reject non-`main` refs before receiving
production credentials or mutation authority. Season replay keeps production configuration out of pull requests and
uses its fallback there. Protected checkouts do not persist the GitHub credential, and repository policy fails closed
if these boundaries regress.

| Check | Result |
|---|---|
| Regression against old workflows | Expected fail: 67/74 focused policy tests passed; 7 ref/credential contracts failed |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 74/74 |
| `node --test scripts/ci/*.test.mjs` | Pass, 105/105 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 0 top-level write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks | Pass: 16 successful, 3 expected skips, 0 failed/pending |
| Hosted PR season replay | Pass; production `Rules from database` step skipped |
| Post-merge run `49617505951` | Pass: tests, fresh-database SQL checks and automatic Supabase deploy |
| Other post-merge checks on `2a08d6b` | Pass: Tests, Security and real-handler integration |
| `git diff --check` | Pass |

No privileged workflow was manually dispatched. The merge push automatically triggered the existing Supabase deploy
because `deploy.yml` changed; it deployed reviewed `main`, and SEC-014 itself contained no migration, Edge Function
or product-code change. No Android Store publication, smoke mutation, admin reset or season replay was initiated,
and no B3.0b mode or secret value was changed by SEC-014.

### SEC-015 Wave alerts OIDC ref isolation — 2026-12-16, PR #299

The Wave alerts job now receives `id-token: write` only on reviewed `main`, and its checkout cannot persist the
repository credential. Policy mutations cover both controls without changing the schedule, runner or production
handler contract.

| Check | Result |
|---|---|
| Regression against old workflow | Expected fail: 75/76; aggregate check reported missing main gate and persisted checkout credential |
| `node --test scripts/ci/check-workflow-permissions.test.mjs` | Pass, 76/76 |
| `node --test scripts/ci/*.test.mjs` | Pass, 107/107 |
| `node scripts/ci/check-workflow-permissions.mjs` | Pass: 18 explicit workflows, 0 top-level write-scoped |
| Workflow YAML parse | Pass, 18/18 with Python/PyYAML |
| `node --check` on both changed JS files | Pass |
| Hosted PR checks on `9bde23c` | Pass: 15 successful, 3 expected skips, 0 failed/pending |
| Post-merge checks on `2858fee` | Pass: Tests, Security and real-handler integration |
| `git diff --check` | Pass |

No workflow was manually dispatched. GitHub reports scheduled run `49690625408` as successful on `main` at
`9bde23c`, but its timestamp precedes the merge metadata, so the next schedule remains the unambiguous post-merge
runtime check. No production data, secret value, Supabase/API/database configuration, B3.0b mode or Flutter/product
code changed. PR #299 merged as `2858fee` without agent auto-merge.

## 2026-12-25 — Pre-release reference point · da40a9e

The [test evidence](../audits/2026-12-25/AUDIT_TEST_EVIDENCE.md) records commands, results and limits for the audited SHA.
CI passed 974 Flutter tests, 646 Deno tests and 25 integration checks.
The [release gates](../audits/2026-12-25/RELEASE_GATE.md) track the remaining device, delivery and recovery evidence.

## 2026-12-25 — AUD-001 · Guardian SOS

Regression coverage includes concurrent requests, stale revisions, partial provider
responses, offline and timeout states, retry, cancellation and local controls.
The integration smoke case runs only on loopback with an isolated hike and no recipients.

`node --experimental-transform-types --test supabase/tests/v1/guardian.test.ts`
passed 16/16 in an offline scratch copy with Node test/assert adapters and live I/O disabled.
On `e0c8186`, `deno test --node-modules-dir=none --no-check --allow-net --allow-read --allow-env supabase/tests/ supabase/functions/_shared/`
passed 649/649. `deno run --allow-net --allow-env --node-modules-dir=none scripts/ci/integration/v1-smoke.ts`
passed 30/30 against a fresh local Supabase stack, including concurrent SOS and cancellation.
`flutter analyze` and the Android test APK build passed. The cancellation widget test now
advances the fake clock before awaiting the Dio request. See [PR #361](https://github.com/bronukgroup123-huy/desktop-tutorial/pull/361)
for the final `flutter test` and `flutter test --no-pub` runs. No production changes or real
SOS, push, Telegram or emergency calls. Device delivery remains a separate release gate.

## 2026-12-25 — `public.users` write access

| Check | Result |
|---|---|
| Regression test before / after the migration | fails / passes |
| 100 migrations on a clean database; upgrade of a populated one | pass; rows unchanged |
| SQL tests | 43/43 |
| Deno tests | 649/649 |
| `v1-smoke.ts` (local dispatcher) | 30/30 |

## 2026-12-25 — AUD-003, AUD-006 · Guardian delivery and hike tracking

| Check | Result |
|---|---|
| 101 migrations on a clean database | pass |
| SQL tests | 44/44 |
| Deno tests | 654/654 |
| `v1-smoke.ts` (local dispatcher) | 30/30 |
| `flutter analyze`, `flutter test` | clean, 990/990 |
| Locked phone for over an hour, real push | not checked, needs a device |

## 2026-12-25 — Honest air-alert status and poisoning advice

| Check | Result |
|---|---|
| Deno tests | 655/655 |
| `flutter analyze`, `flutter test` | clean, 992/992 |
| Live alerts.in.ua answers | not checked, synthetic fixtures only |

## 2026-12-25 — AUD-007, AUD-008, AUD-009 · Recognition

| Check | Result |
|---|---|
| `flutter analyze`, `flutter test` | clean, 1000/1000 |
| Model bundle tests repeated 25 times | pass |
| Update of the real 306 MB model on a phone | not checked, needs a device |
| Threshold on independent field photos | not done, needs the owner |

## 2026-12-28 — B6.3 stage 1

Server-only Pro foundation with synthetic regression coverage. Local PostgreSQL 17/PostGIS single-user migration run:
111 applied, 41/50 SQL tests passed; nine role-sensitive tests fail identically on baseline in this restricted
standalone mode. Normal CI remains the role/RLS and HTTP integration gate. New entitlement regression red before,
green after; 140 targeted Deno tests passed with a temporary exact-version import map; targeted type checks passed.
No purchase flow, live credentials, production changes or real handset verification.

### Pro stage 4 candidate — 2026-12-28
| Check | Result |
|---|---|
| Flutter analyzer | clean |
| Flutter tests | 1057/1057 |
| Deno tests (exact dependency imports, TZ=UTC) | 701/701 (includes shared billing tests) |
| Targeted Deno type checks | passed |
| Flutter/OpenAPI models and script tests | 18 models, 5/5 |
| Local Supabase/PostGIS, integration smoke, Android APK | pending GitHub CI |
| Real handset, isolated store/staging | pending; no production changes |
- Follow-up settings change: analyzer clean, profile/gallery stress 194/194; focused retention regression 1/1.

### Pro stage 5a candidate
| Check | Result |
|---|---|
| Flutter analyzer / full tests | clean / 1061/1061 |
| Profile and cache focused tests | 14/14 |
| Billing Deno fixtures / targeted type check | 14/14 / passed |
| PGlite migration fixture | active, Free, guest, Master, refund, expiry, RPC grants passed |
| OpenAPI model contract / script tests | 18 models / 5/5 |
| GitHub full CI and device/store QA | pending |

### Pro stage 5b candidate
| Check | Result |
|---|---|
| Dart analyzer | clean |
| Flutter full suite (before two added widget tests) | 1062/1062 |
| Focused comparison Flutter widgets/repository | 19/19 |
| Deno full suite / targeted type checks | 709/709 / passed |
| PGlite minimal migration fixture | atomic quota, guest/free/foreign, replay, refund, privileges passed |
| OpenAPI model contract and tests | 18 models, 5/5 |
| Full Supabase/PostGIS and real HTTP concurrent test, APK | pending GitHub CI |
| Actual store, device and staging | not verified |

### Pro stage 5c candidate
| Check | Result |
|---|---|
| Dart analyzer / final complete Flutter suite | clean / 1066/1066 |
| Forecast layout and weather maps focused after fix | 8/8 |
| Deno complete suite / targeted type checks | 718/718 / passed |
| Batched provider and cache fixtures | 9/25 points, one HTTP miss, zero hit, no fallback fanout, engine reuses injected weather |
| PGlite minimal SQL fixture with stubbed geometry | grid sizes and region separation, access, role grants passed |
| OpenAPI model contract / script tests | 18 models / 5/5 |
| GitHub CI: actual PostGIS, role/RLS, real HTTP handlers and APK | pending |
| Commercial Open-Meteo, real device, provider load | not verified |

### Pro stage 5d candidate
| Check | Result |
|---|---|
| Dart analyzer, complete Flutter | clean / 1069/1069 |
| GPX client focused widgets | 3/3 |
| Full Deno and targeted type checks | 724/724 / passed |
| GPX 1.1 official XSD | synthetic GPX valid |
| PGlite SQL fixture (minimal schema) | archive move/recovery, access, 24h/720h, downgrade, SOS passed |
| OpenAPI contract and checks | 18 models, 5/5 |
| Real Supabase SQL/RLS/HTTP and Android native APK | pending CI |
| Physical Android document picker and cron staging | not verified |

### Pro stage 5e candidate
| Check | Result |
|---|---|
| Dart analyzer | clean |
| Full Flutter / focused Ukraine widgets | 1072/1072 / 3/3 |
| Full Deno suite and full type check | 726/726 / passed |
| PGlite SQL fixture (stub geometry) | 27 boundaries, cache, invalidation, role grants, denied Free/guest/refund, Master passed |
| OpenAPI and auth matrix | 18 models, 5/5 script tests; 20 Edge endpoints |
| Actual PostGIS size, SQL, HTTP and Android APK | pending GitHub CI |
| Physical Android and staging | not verified |

### Pro staging billing acceptance candidate
| Check | Result |
|---|---|
| Deno billing suite and targeted typecheck | 20/20, passed (exact npm lock integrity) |
| PGlite minimal schema | default-off, registered tester, dual-switch denial, revocation and grants |
| Python Android bundle and staging configuration fixtures | 10/10 |
| OpenAPI model contract / Edge auth matrix | 18 models, 5/5 script; 20 endpoints |
| GitHub actual DB/HTTP / Android APK | pending |
| Google Play sandbox, closed track, staging and physical phones | owner acceptance; not verified |

Final Dart analyzer: clean; focused billing/paywall 15/15; whole Flutter 1074/1074.

### Combined CI remediation candidate
| Check | Result |
|---|---|
| Dart analyzer / full Flutter after lint 6 corrections | clean / 1085/1085 |
| node-forge 1.6.0 exact package | SHA512 verified, standalone npm audit and direct OSV query zero |
| Firebase Admin synthetic initialization | passed; no Google/push or real key |
| Node lock/contract/auth/workflow checks | 111/111 |
| Python billing bundle/build | 10/10 |
| Full frozen Deno and expanded OSV on corrected tree | pending CI |
| Actual staging, Google Play, Android physical acceptance | not verified |

### Independent Pro review 2026-12-29 — exact updated combined draft #384
| Check | Result |
|---|---|
| Regression reproduction | red Flutter, SQL, Deno, Node; linked evidence in PRO_RELEASE_GATE |
| Flutter focused / watcher + clock guard / analyzer | 56/56, 5/5, clean |
| Deno targeted local typecheck + tests | 91/91; separate forecast sweep 269/269 |
| Documentation / Node governance / workflow permissions | 2/2, 82/82, 18 checks |
| New add-only DB migrations | 20261229133500, 20261229133600 |
| Full frozen GitHub CI (exact new #384) | required |
| Actual RevenueCat/Google Play sandbox/physical Android | unverified; see PRO_SETUP §9.4 |
| Production, sales | not changed; OFF / NO-GO |

### ADR-019 — private photo storage and capacity follow-up (29.12.2026)

| Check | Result |
|---|---|
| Real JPEG/PNG/WebP output and size bound | pass; synthetic high-entropy PNG 3,001,983 B → 23,727 B |
| Restricted coder policy; malformed / animated / oversized input | pass |
| EXIF verification, thumbnail failure, retry, cleanup and old client | targeted Deno tests passed locally |
| New Android client account-scoped copy, no backup | local Flutter focused suite passed; actual device not yet tested |
| Docker Supabase integration/real storage, frozen graph, Android APK, full Security | pending CI |
| Hosted Edge bundling, CPU/memory, old APK rollout and data retention | acceptance gate, not production verified |

No production actions. Old full photos preserved during migration planning.

### 2026-12-30 — Android native page-size gate
- Red exact #384 APK; local official replacement ELF aligned for both
  arm64 and x86-64. Three synthetic checker tests, 17 signing-policy tests,
  10 billing fixtures; workflow permissions valid. Model host parity
  11/11 exact; Android device/Play acceptance remains unverified.
- Full APK and ephemeral AAB CI requested on this candidate. See
  [ANDROID_NATIVE_RUNTIME.md](../ANDROID_NATIVE_RUNTIME.md).

### 2026-12-31 — PERF full-client audit (base 6bcf0dca)

| Check | Result |
|---|---|
| SDK / lockfile offline setup | Flutter 3.47.9, Dart 3.13.7; 183 verified hosted archives, 2 historical lint versions |
| Historical reference | 99bdc848: geometry/forest 1/1; new base 4/4; fixed 1/1 |
| Fail-first synthetic checks | 22 intended red → green across providers, forecast, map, profile, safety, auth and recognition |
| Forecast focused | 72/72; map 12/12; root region/clock/lab 8/8 |
| First full Flutter test run | 1142/1143; one existing test assumed unwrapped AssetImage, corrected without reducing visual assertions |
| Flutter analyze | `flutter analyze --no-pub` no issues |
| Full Flutter test re-run | `flutter test --no-pub --concurrency=2 --reporter expanded`: **1143/1143 passed**, 0 failures |
| Git diff / scope | Client and tests plus docs only; no picks/original store, server, migrations, dependencies or production changes |
| Final exact GitHub CI | Pending on the single draft PR |
| Physical Android FPS, GPU, actual compositor drops, offline/Play/RevenueCat/SOS | Not measured/verified; see [PERFORMANCE_AUDIT.md](PERFORMANCE_AUDIT.md) and [PHONE_CHECKS.md](PHONE_CHECKS.md) |

### 2026-12-31 — security code re-audit
- See [scope, exact commands, red→green evidence](SECURITY_CODE_AUDIT_2026-12-31.md)
  and [isolated Strix checklist](SECURITY_ACCEPTANCE_STRIX.md).
- Main advanced from 62fd1a74 to 4a1cc292 during work; integrated locally.
- No production, secrets, real purchases or real SOS. Staging/physical
  acceptance remains a separate owner-controlled release gate.

### 2026-12-31 — #401 diagnostic follow-up
- Prior head 09f9ead: 9/9 hosted CI, 1162/1162 full Flutter rerun. New tests red→green, 55/55 targeted and 93/93 broader Deno; actual native stack, private fields and Guardian claim/result. Strict source type check passed using manual dependency resolution with skipLibCheck; fresh frozen CI pending. No production actions.
