# Engineering progress

> **2027-01-01 — зсув сусідніх знахідок:** дві знахідки автора, опубліковані поруч в одну мить, дістають місця так само, як
> опубліковані по черзі. Перед записом база під блокуванням автора звіряє, чи не з'явилася поруч інша його точка; з'явилася —
> місце рахується знову. Винятки правил (контур лісу, малий гай) — без змін, ADR-019 §19.6. Міграція `20270101130000`.
> Гонка справжніх обробників на локальній базі (40 авторів, по дві публікації): до — два зсуви в 10 авторів, після — в
> жодного; стара й нова функції водночас, як під час оновлення, — у 5, усі публікації успішні. Після оновлення функцій
> гарантія повна. `check-pick-shift-concurrency.sh` перевіряє всі 16 пар «створити / опублікувати» × «нова / стара».

> **2027-01-01 — ранкові сповіщення про хвилі:** розсилку щохвилини з 07:15 до 10:00 за Києвом (улітку й узимку) веде розклад
> бази, бо GitHub запускав її лише вдень; його запуск лишився запасним і попереджає, якщо ранковий не спрацював. Сервер
> відповідає базі одразу, а людей перевіряє у фоні: довгий запит затримав би Наглядача, який працює через ту саму чергу
> (перевірено на локальній базі). Міграція `20270101120000`. Тести: Deno 826, SQL 63 файли, перевірки CI 146.
> Не перевірено: робота на справжньому сервері — видно лише після злиття, наступного ранку.

> **2027-01-01 — шоста взаємна перевірка (#404):** відлік часу походу зберігається разом із походом, тож після перезапуску
> застосунку давні й нові виміри — на одній шкалі, а час уже записаних точок не змінюється; вік надсилається для кожного пакета.
> Коли вік довести нічим (телефон перезавантажили), сервер не показує місце щойно отриманим. Видалення акаунта не стирає даних
> попередньої версії іншої людини, а свої — стирає. Прогноз віддає лише дні поспіль. Тести: Deno 824, SQL 62 файли, Flutter 1227.
> Відома межа: телефон перезавантажили й водночас переклали годинник вручну — точний час точок, записаних до цього й ще не
> надісланих, відновити нічим; порядок правильний, а свіжим стає лише новий вимір.

> **2027-01-01 — п'ята взаємна перевірка (#404):** час вимірів походу не залежить від переведення годинника телефону. Застосунок
> рахує вік за часом від увімкнення телефону (`hike_clock.dart`) і тримає весь трек на одній шкалі; сервер упізнає вже записаний
> вимір і пакет, у якому є точки до й після переведення. Не перевірено: справжній телефон (рядок 44 у `PHONE_CHECKS.md`).

> **2027-01-01 — четверта взаємна перевірка (повторний огляд #404):** місце в поході змінює одна дія бази — лише вперед за часом
> виміру; той самий вимір застосунок позначає тим самим часом. Прогноз точки віддаємо лише із записаним «готово»; обірваний
> розрахунок не займає місця нової ділянки. Дані попередньої версії без власника: відповідь «чиї» несе сам профіль. Сповіщення про
> хвилю: очікування на інший процес не коштує спроби, непідтверджене надсилання видно в підсумку розкладу. Погода: день, якого
> немає в календарі. Тести: Deno 819, SQL 62 файли, Flutter 1210, перевірки CI 145; паралельні сесії й оновлення заповненої бази —
> локально. Не перевірено: телефони, sandbox, staging.
> Відома межа черги Наглядача: сервіс міг прийняти сповіщення, а процес — зупинитись до запису «прийнято»; тоді воно піде ще раз
> (дубль замінюється на екрані). Так само, коли SOS скасували в ту мить, як сповіщення вже передано сервісу.

> **2027-01-01 — третя взаємна перевірка (зауваження Codex до #404):** місце в поході (повтор пакета не освіжає), черга тривог,
> сповіщення про хвилю (одна бронь, без назви ділянки), дані попередньої версії без власника, цілість файлів моделі, відбиток
> фото знахідки, аналіз як одна операція, межа часу звірки оплат, погодинна погода, перевірки CI. SQL-тести тепер не пропускають
> порожнє значення (`IS DISTINCT FROM`); це виявило один тест, який нічого не перевіряв. Тести: Deno 809, SQL 62 файли,
> Flutter 1206; паралельні сесії на локальній базі — без подвійних списань і дублів. Не перевірено: телефони, sandbox, staging.

> **2026-12-31 — друга взаємна перевірка (зауваження Codex до #403):** похід із Наглядачем (скасований старт, свіже місце, черга
> тривог), аналізи ділянок (списання й повернення за той самий день), сповіщення про хвилі, повтор знахідки, перевірка файлів моделі,
> отруйний вид на одному з кадрів, «Перевірити сповіщення» саме цього телефона, стани покупки Pro, повна доба погоди, перевірки CI.
> Міграція `20261231160000` лише додає. Тести: Deno 799, SQL 62 файли на локальній базі, Flutter 1197. Не перевірено: справжні
> телефони, sandbox оплати, staging.

> 2026-12-31: #401 diagnostic follow-up: native error type, bounded provider code and redacted source location; Guardian claim/result causes. 55/55 targeted and 93/93 broader Deno tests. [Evidence](SECURITY_CODE_AUDIT_2026-12-31.md).

> **2026-12-31 — security code audit:** [coverage and test evidence](SECURITY_CODE_AUDIT_2026-12-31.md), [isolated owner acceptance](SECURITY_ACCEPTANCE_STRIX.md). Code/CI only; no production access.

## Session 2026-11-22

Date and commit: 2026-11-22, branch codex/security-guard-service-endpoints, security commit 072ed76185930c893e5a83ace8af68b58a9751a1, baseline c8f12f5e075bbc47ed78da17af1acaf87a1a3216.

### Completed

- Reconciled the current repository with ADRs, backend plan, API, auth flow, database documentation, recent merge history, and CI workflows.
- Confirmed that NEXT_TASK.md is stale relative to merged work through PR #107.
- Audited Flutter structure, Supabase functions and migrations, Android configuration, test inventory, and iOS presence.
- Implemented SEC-001. Internal Guardian tick, notify, and retry jobs now require the exact service-role bearer token.
- Protected the Telegram test endpoint and excluded it from future deployments. The deployment workflow deletes an existing deployed copy after merge.
- Added four negative and positive service-auth tests.
- Prepared persistent audit, roadmap, backlog, quality, security, progress, and blocker records.
- Prepared a disabled-by-default scheduled Codex workflow with concurrency and PR-only delivery.

### Verified

- Targeted Guardian service-auth test passed 4 tests.
- Deno check on the new service-auth helper passed.
- Web Guardian Vitest suite passed 16 tests.
- Web Guardian Next.js production build completed successfully.
- Git diff whitespace check passed before the security commit.

### Problems and residual risks

- Full Deno checks and tests are blocked by denied access to deno.land and jsr.io.
- Flutter analyze, tests, and Android builds are blocked because the Dart SDK download from storage.googleapis.com returns 403.
- Fresh database and SQL/RLS checks require more Docker storage than this runtime provides.
- GitHub metadata and PR creation are blocked by an invalid GH_TOKEN and blocked unauthenticated API access.
- SEC-002, SEC-003, and the remaining endpoint authorization matrix are unresolved.

### PR

Branch codex/security-guard-service-endpoints was pushed to origin. PR creation failed because GitHub GraphQL returned 403 with the configured invalid token. Review URL:

https://github.com/bronukgroup123-huy/desktop-tutorial/pull/new/codex/security-guard-service-endpoints

### Next task

SEC-002. Harden public.import_forest_zones_batch(jsonb) and add negative privilege tests.

### Blockers

See docs/agent/BLOCKERS.md.

## 2026-11-22 02:35 UTC — second pass: verified baseline, audit, SEC-002, autonomous cycle (Claude)
- Branch / SHA: main @ 50f93ec (baseline); claude/sec-002-definer-privileges @ PR #109; claude/agent-state (this)
- Done:
  - Reproduced the full baseline that was blocked in the Codex runtime (Flutter, Deno, fresh DB).
  - Second-pass audit: SECURITY DEFINER privileges on a real database (8 functions exposed), Edge Function
    authentication matrix, legacy Guardian v0 / demo / weather proxy still deployed (SEC-005), rating has no
    sources (PROD-001), web-guardian dead link pages (WEB-001). AUDIT, SECURITY_REPORT, QUALITY_REPORT,
    BACKLOG and BLOCKERS updated.
  - SEC-002 fixed: migration + regression test + local DB harness → PR #109.
  - Autonomous cycle: docs/agent/AUTONOMY.md runbook, scripts/agent/bootstrap.sh, deno import map,
    scheduled task trig_01Bc28cWHYwhYc8uHrE2t8iF («Mushroom Radar — autonomous cycle», every 4 h at :30,
    first run 2026-11-22 04:38 UTC) delivering into session_01QAqVzCi4Q7QaBgkAWQxUoK.
- Checks:
  - `flutter analyze` → no issues; `flutter test` → 309 passed
  - `deno test … supabase/tests/` → 637 passed, 0 failed
  - `deno check … supabase/functions/*/index.ts` → 33 errors (legacy only, see QUALITY_REPORT)
  - `scripts/dev/local-db/run.sh` → 61/61 migrations, 13/13 SQL tests (main); 62/62 and 14/14 with PR #109;
    new test fails without the migration
  - bootstrap.sh Deno step → installs deno 2.5.6 into a clean directory
- Problems / residual risks: production changes only after owner merges (BLK-008); no staging (BLK-007).
- PR: #109 (SEC-002); agent-state PR (this)
- Next: SEC-005 — retire legacy Guardian v0, demo and weather-proxy endpoints
- Blockers: see BLOCKERS.md (owner: merge #109; optional Codex setup)

## 2026-11-22 04:40 UTC — scheduled run 1: SEC-005 + QA-002
- Branch / SHA: claude/sec-005-retire-legacy-endpoints (PR #111)
- Open agent PRs checked first: #109 and #110 — Tests (incl. migrations job on Supabase CLI) and Security green.
- Done: retired legacy Guardian v0 (14 owner functions, guardian-tick/-notify/-retry + cron jobs + notify
  trigger), guardian-demo-create, forecast-weather and the legacy forecast; 18 unused _shared/guardian modules
  removed (static import graph); deploy.yml deletes them from the project; migration 20261122110000 +
  SQL regression retired_guardian_v0.sql; smoke-test.yml rewritten for v1 (200 / 401 / 404 checks);
  full deno check made blocking (QA-002); docs updated.
- Checks:
  - `scripts/dev/local-db/run.sh` → 62/62 migrations, 15/15 SQL tests; new test red without the migration
  - `deno test … supabase/tests/ supabase/functions/_shared/` → 579 passed, 0 failed
  - `deno check supabase/functions/*/index.ts supabase/tests/ supabase/functions/_shared/` → 0 errors (was 33)
  - Flutter not touched
- Problems / residual risks: production deletion happens on merge; legacy v0 tables kept (BLK-009);
  deploy.yml still sets legacy SMS/TextBee secrets (harmless, cleanup later).
- PR: #111
- Next: SEC-003 — rate limiting must not fail open
- Blockers: unchanged (owner merges #109, #111, #110)

## 2026-11-22 07:39 UTC — SEC-003 fail-closed rate limiting (Codex)
- Branch / SHA: `codex/sec-003-rate-limit-fail-closed` @ `569e6212d19802ca6bd161b5f6d29fb13591172e`
- Done: removed the non-atomic direct-table fallback and fail-open path; validated object and PostgREST
  array RPC results; mapped undecidable rate limits to retryable `503 rate_limit_unavailable` for v1,
  legacy public reads and the legacy mutation endpoint; added seven regression tests.
- Checks: targeted Deno tests → 7 passed / 0 failed; type-check of shared limiter, v1 HTTP, regions,
  catalog and test → pass; lint of all changed TypeScript files excluding the repository-wide existing
  `no-import-prefix` rule → pass; `git diff --check` → pass.
- Problems / residual risks: isolated `picks` type-check is blocked before analysis because `jsr.io` cannot
  provide the existing `djwt` dependency in this runtime; blocking CI must run the full suite.
- PR: branch pushed; creation pending because the Codex `GH_TOKEN` is invalid (BLK-001). Compare URL:
  https://github.com/bronukgroup123-huy/desktop-tutorial/pull/new/codex/sec-003-rate-limit-fail-closed
- Next: SEC-004 — enable platform JWT verification by default with an explicit public/service/webhook matrix.
- Blockers: BLK-001 (PR creation), BLK-007 (staging verification).

## 2026-11-22 07:55 UTC — SEC-004 Edge Function JWT matrix (Codex)
- Branch / SHA: `codex/sec-004-edge-jwt-matrix` @ `cb96b1c299900d6fdedd0fc10792adeb527e8c4a`
- Done: classified all 17 deployed Edge Functions in one machine-readable auth matrix; made gateway JWT
  verification the deployment default; limited bypass to seven reviewed public/mixed/webhook functions;
  mirrored the bypasses in `config.toml`; added a blocking CI drift checker and manual deployed smoke checks
  for public access, missing/malformed/anon-role tokens, service endpoints and webhook secrets.
- Checks: Node matrix tests → 4 passed / 0 failed; repository matrix check → 17 classified, 7 bypasses;
  workflow YAML parse → pass; Supabase CLI parsed config and then stopped because no local container is
  running; `git diff --check` → pass.
- Problems / residual risks: platform behavior cannot be exercised pre-merge without staging; production
  smoke is intentionally manual and has not been run. Full repository CI is pending on the PR.
- PR: branch will be pushed; creation may require the compare URL because Codex `GH_TOKEN` remains invalid.
- Next: SEC-006 — private-data and IDOR/BOLA negative tests.
- Blockers: BLK-001 (PR creation), BLK-007 (staging verification).

## 2026-11-22 08:27 UTC — SEC-006 private-data / IDOR negative coverage (Codex)
- Branch / SHA: `codex/sec-006-private-data-idor-tests` @
  `40490e4937b0fec15fcd897afe7bbfb866c2195c`
- Done: audited existing endpoint and RLS coverage for precise/private picks, Guardian routes, friends and
  trophies; added the missing direct RLS regression for the private `mushroom-photos` bucket. It proves
  two-user folder isolation, denial of foreign and server-only paths, and denial for anon.
- Checks: targeted PostgreSQL 16 bootstrap + storage migration + new SQL test → pass; `git diff --check` →
  pass. Targeted Deno suite did not execute because `jsr.io/@std/assert` was unavailable in this runtime.
  Full local Supabase startup was also blocked by ECR access and the rootless Docker extraction quota;
  blocking PR CI must run all 63 migrations, 16 SQL scripts and Deno tests.
- Problems / residual risks: no staging project for deployed IDOR smoke tests; full PR CI pending.
- PR: branch will be pushed; creation may require the compare URL because Codex GitHub API auth remains
  unavailable (BLK-001).
- Next: AND-001 — ensure store artifacts can never fall back to the public test signing key.
- Blockers: BLK-001 (PR creation), BLK-007 (staging verification).

## 2026-11-22 08:44 UTC — AND-001 Android signing separation (Codex)
- Branch / SHA: `codex/and-001-store-release-signing` @
  `2184704397941e10d2662ceb71b6d9e31290a34c`
- Done: made the rolling Android workflow test-only and removed all store secrets from it; added a separate
  manual store AAB workflow requiring four signing secrets; added Gradle fail-closed checks for required,
  partial or missing release signing; clearly renamed artifacts and documentation; added a blocking CI guard.
- Checks: Android signing Node tests → 6 passed / 0 failed; repository signing guard → pass; existing Edge
  auth tests/matrix → pass; workflow YAML parse → pass; Bash syntax for all changed workflow scripts → pass;
  `git diff --check` → pass.
- Problems / residual risks: Flutter/Gradle could not run locally because the restored Flutter checkout lacks
  Dart SDK artifacts and `storage.googleapis.com` is denied. Android PR CI must compile both Gradle and the
  test APK. A real store AAB cannot be validated without the owner's signing identity (BLK-011).
- PR: branch will be pushed; creation may require the compare URL because Codex GitHub API auth remains
  unavailable (BLK-001).
- Next: check this PR's Android/Tests CI; after merge, continue the highest-priority backend/CI task without
  entering Claude's product/UI files.
- Blockers: BLK-001 (PR creation), BLK-011 (real store signing validation).

## 2026-11-22 16:09 UTC — QA-003 Flutter/OpenAPI model contract (Codex)
- Branch / SHA: `codex/qa-003-openapi-model-contract` @
  `91cd6207d9a541b094dbe7c52bb1f07c556b9c9b` (implementation; documentation commit follows).
- Done: added a blocking compatibility guard for 18 core Flutter/OpenAPI model bindings and five focused
  parser/drift tests. The initial red run found genuine analysis contract drift; documented the implemented
  `refresh: weather`, weather freshness, day parts, rain spans, hazards and per-day other-species fields.
- Checks: contract tests 5 passed / 0 failed; repository guard 18 models passed; Android signing tests 6/6;
  Edge auth tests 4/4 and 17-function matrix; OpenAPI/workflow YAML parsing and `git diff --check` passed.
- Problems / residual risks: the focused static guard checks top-level consumed/required keys, not complete
  nested types, enums or nullability. Flutter analyze/tests did not run locally because the restored SDK is
  incomplete; blocking PR CI remains authoritative.
- PR: branch pushed. GitHub GraphQL creation returned `403 Forbidden`; create/review without automerge at
  https://github.com/bronukgroup123-huy/desktop-tutorial/pull/new/codex/qa-003-openapi-model-contract
- Environment: onboarding draft revision 5 was saved with Flutter 3.47.9 setup, lockfile-safe dependency
  restore, current verification commands and `storage.googleapis.com`. It requires owner Review/Save and
  Publish before a fresh-task Flutter validation; saving the draft did not alter this running instance.
- Next: verify QA-003 PR CI after it is opened/merged, then select the next backend/security/CI backlog item
  without entering Claude's product/UI files.
- Blockers: BLK-001 (API PR creation only); onboarding draft publication for reproducible local Flutter;
  no implementation blocker.

## 2026-11-22 18:38 UTC — CI-001 workflow permissions and credential scope (Codex)
- Branch / SHA: `codex/ci-001-workflow-permissions` @
  `410888b` (permissions guard plus production-secret scoping; documentation commit follows).
- Done: gave all 17 workflows explicit top-level permissions; constrained deploy/smoke to `contents: read`;
  removed production secrets from job scope; made API-key extraction fail closed; masked dynamic anon,
  service-role and user JWT values; added a blocking repository guard with seven regression tests.
- Checks: workflow-permission tests 7 passed / 0 failed; repository guard reports 17 explicit and four
  reviewed write-scoped workflows; three YAML files and 26 shell blocks parse; existing OpenAPI, Android
  signing and Edge auth guards pass; `git diff --check` passes.
- Problems / residual risks: GitHub repository-default rights remain unobservable because the API returns
  403. Live smoke/deploy was not run and must remain outside an agent branch.
- Owner decision: Codex API automation is paused; `codex/aut-001-five-hour-cycle` must not be merged. Work
  continues only interactively after an owner message (BLK-005).
- PR: branch pushed; GitHub GraphQL creation returned `403 Forbidden`. Review without automerge at
  https://github.com/bronukgroup123-huy/desktop-tutorial/pull/new/codex/ci-001-workflow-permissions
- Next: verify CI-001 PR CI, then select another Codex-owned security/backend/CI item.
- Blockers: BLK-001 affects direct PR creation only; no implementation blocker.

## 2026-11-24 — manual state reconciliation (Codex)
- Baseline: `main` / `origin/main` at `b710d10e1061719c7a7bb0357935910e8b76cf9b` (merge PR #119).
- GitHub: PRs #108–115 and #117–119 are merged. PR #116 is open, docs-only, `CONFLICTING/DIRTY`, and stale
  relative to merged UI-001, AND-001, QA-003 and CI-001 work. No PROD-001 implementation PR is open.
- Main CI: `Tests` (Flutter, Deno, fresh migrations), `Security` and `Deploy to Supabase` passed on `b710d10e`.
  The most recent Android test APK passed on `f0e2a829` (PR #115 merge), not on the final documentation/CI SHA.
- Confirmed open defect: scheduled `Wave alerts` failed three consecutive runs with curl exit 22, most recently
  run `45211395928` on `b710d10e`. Exact HTTP response is absent from check annotations; no production retry
  or probe was performed.
- Data workflow findings: Dependabot PRs #3/#23 fail the secret-dependent `Supabase public config` job;
  PR #23 additionally fails the OSM-label download step with curl exit 22 and no artifact. Generator unit/type
  checks pass, so these failures do not currently demonstrate a generator regression.
- Code/docs reconciliation: `rating_events`, `compute_level` and rating award sources are absent; public picks
  still use the temporary hard-coded 201-point/5-per-day rule. `flutter_client/ios` is absent. NEXT_TASK,
  BACKEND_PLAN, AUTH_FLOW and DB_SCHEMA contain material historical assumptions and require DOC-001.
- Changes in this session are documentation only: BACKLOG status/priority corrections plus current GitHub/CI
  evidence. No workflow, product code, production system or external automation was changed.
- Recommended next Codex task: OPS-001, because a current scheduled product workflow is failing and it does
  not overlap the historically Claude-assigned PROD/UI work. Wait for the owner's explicit command.

## 2026-11-24 — OPS-001 wave-alert workflow recovery (Codex)
- Baseline: `main` at `ec7eba26799f62c205038fdeab0b916b57e58e2a` (PR #120 merged); branch
  `codex/ops-001-wave-alert-workflow`.
- Evidence: every scheduled `Wave alerts` run since the workflow was introduced failed immediately in the
  single `Send wave alerts` step with curl exit 22. The workflow omitted the `apikey` header that the same
  repository uses for service-role Supabase calls, and combined Management API/key lookup and Edge Function
  invocation into one opaque shell step.
- Done: replaced the inline curl with a tested Node runner; the Edge Function request now sends both
  `Authorization` and `apikey`; missing secrets/key, Management API failures, Edge HTTP failures and malformed
  success payloads fail closed with stage-specific diagnostics. Only a validated snake_case remote error code
  may reach logs; key material and response messages do not. Production secrets are scoped to the consumer
  step, and the dynamic service key is masked before use.
- Regression protection: the blocking workflow guard requires the tested runner and rejects job-scoped
  secrets for `wave-alerts.yml`; the old `main` workflow fails this new guard as expected.
- Local checks: `run-wave-alerts.test.mjs` 8/8; `check-workflow-permissions.test.mjs` 8/8; repository workflow
  guard passed (17 workflows, four reviewed write-scoped); Node syntax, workflow YAML parse and
  `git diff --check` passed.
- Safety: no scheduled/manual dispatch, production request, secret read or deployment was performed. A live
  success can only be confirmed after owner review/merge through the next schedule or an owner-authorized run.
- Ownership: PR #116 was reviewed for boundaries. Codex retains OPS/CI/security/release infrastructure;
  Claude retains UI/PERF/PROD/WEB/DOC work unless the owner directly reassigns it.
- Commit / PR: `6935859` / PR #121. No auto-merge; full PR CI and post-merge scheduled verification pending.

## 2026-12-06 — OPS-003: bounded legacy fallback for scheduled wave alerts (Codex)
- Baseline: `main` at `a8b8fef`; branch `codex/ops-003-wave-alert-key-fallback`. Scheduled runs through
  `47530223334` fail after reaching the deployed handler with `HTTP 401 (unauthorized)`: the Management API key
  selected by the runner is not among the keys visible to `serverServiceKeys()` in the Edge Function runtime.
- Done: the runner still tries the `default` secret first, but retains the single validated legacy `service_role`
  key as a bounded compatibility candidate. It retries only after the handler's exact fail-closed
  `401 { error: "unauthorized" }`; gateway/API errors, malformed responses and business failures are not retried.
  Both candidates are masked before the first invocation and neither is sent through `Authorization` or `apikey`.
- Regression: the new handler-rejection scenario failed against the pre-fix runner (9/10 passed, expected failure),
  then passed after the fix. Focused runner tests pass 11/11; all Node CI regression tests pass 40/40; workflow
  permissions guard, Node syntax and `git diff --check` pass. Deno/Flutter were not available locally; PR #213 CI
  passed Deno unit tests, Flutter analyze/tests, fresh migrations, real-handler integration, Gitleaks, dependency
  security and artifact round trip.
- Safety: no production workflow dispatch, Edge Function invocation, secret inspection, deployment or data mutation
  was performed. After Claude PR #207 merged, this branch absorbed current `main` without conflict and updated
  OPS-003/BLK-019 to `in review`; mark them resolved only after #213 merges and a scheduled run succeeds.

## 2026-11-25 00:40 UTC — scheduled run 3: PROD-001 step 0 (Claude)
- Outage: 15 runs queued 2026-11-22 16:34 → 2026-11-25 00:34 while the session worker restarted; processed as
  one run (BLK-012).
- Sync: merged since run 2 — #115 (UI-001), Codex #117 (AND-001), #118 (QA-003), #119 (CI-001), #120 (DOC-001
  state reconciliation). Open: Codex #121 (OPS-001). No open claude/* PRs.
- Branch: claude/prod-001-spec
- Done: reconciled docs/tasks/NEXT_TASK.md (written 2026-11-11) with current code and ADR-019 §19.10 into a
  PROD-001 spec with three bounded PRs; numbers checked against ADR-019 §19.10.
- Checks: docs only (no code changed).
- Next: PROD-001a — rating_events, level_of, +1 for EXIF private picks, ADR-019 limits (migration + SQL tests)
- Blockers: BLK-012 (owner confirmation of the Claude cycle), others unchanged.

## 2026-11-25 04:35 UTC — scheduled run 4: PROD-001a (Claude)
- Branch / SHA: claude/prod-001a-rating-server (PR #123)
- Done: migration 20261125100000 — rating_events + trigger (rating = sum, ≥ 0), certificate columns,
  level_of (same bounds as levelOf), +1 for private picks with server-verified EXIF (≤ 5 / 7 days) inside
  create_pick, can_create_pick per ADR-019 §19.10 (private 5 at once + 10 new / 7 days; public from
  forester 7, keeper 15 / 7 days); v1-picks maps the new codes to 429; OpenAPI updated.
- Checks: `scripts/dev/local-db/run.sh` → 64 migrations, 20/20 SQL tests (new rls_rating.sql;
  rls_picks_adr018.sql moved from the daily rule to ADR-019); `deno test` → 588 passed / 0 failed;
  full `deno check` → 0 errors. Flutter untouched.
- Problems / residual risks: limits change on deploy; existing picks give no retroactive points.
- PR: #123
- Next: PROD-001b — v1-me certified level and picks permissions + OpenAPI

## 2026-11-25 08:35 UTC — scheduled run 5: PROD-001b (Claude)
- Open agent PRs: #123 — Tests (incl. migrations) and Security green; #122 docs only.
- Branch / SHA: claude/prod-001b-me-picks (from #123's branch) → PR #124
- Done: v1-me `picks { public_allowed, public_hint_label, private_allowed, private_hint_label }` decided by the
  same can_create_pick as creation; guests get the sign-in hint without a DB call; DB failure → picks null;
  level honours knowledge_certified_at; OpenAPI Me.picks.
- Checks: `deno test` → 592 passed / 0 failed (4 new); full `deno check` → 0 errors;
  `check-flutter-openapi-models.mjs` → 18 models valid.
- PR: #124 (merge after #123)
- Next: PROD-001c — Flutter form uses picks permissions and hints

## 2026-11-25 12:35 UTC — scheduled run 6: PROD-001c (Claude)
- Open agent PRs: #123 and #124 — all checks green (Deno, Flutter, migrations, Gitleaks).
- Branch / SHA: claude/prod-001c-flutter-picks (from #124) → PR #125
- Done: Me.picks; pick form disables «Усі» with the server hint and forces private; private-limit warning
  without blocking save; map FAB «Приватний тук-тук» when public picks are not allowed; profile refresh after save.
- Checks: `flutter analyze` → no issues; `flutter test` → 326 passed (4 new); OpenAPI model contract → valid.
- PR: #125 (merge after #124)
- Next: owner merges the PROD-001 series; meanwhile UI-002 (design tokens) or PERF-001 (static analysis).

## 2026-11-25 17:30 UTC — PROD-001 merged; docs conflicts resolved (Claude)
- Owner merged #123 (server), #124 (v1-me picks), #125 (Flutter). PROD-001 is done; PR #122 (spec + agent
  records) merged main and resolved BACKLOG/PROGRESS conflicts with Codex's OPS-001 records (both kept).
- PR #116 (agent state after run 2) is superseded by #120 and #122 — closed without merge.
- Residual: BACKEND_PLAN B3.7/B3.2 statuses and the pick form in the a11y stress test (follow-up).

## 2026-11-25 16:10 UTC — UI-001b: stress test of the main tabs (Claude)
- Branch: claude/ui-001b-stress-tabs (from main after PROD-001)
- Done: new `test/a11y/tabs_stress_test.dart` (Safety, Forecast area with result, Catalog with the AI banner
  in «not downloaded» state, species card, pick form with public picks not allowed) × the three stress cases.
  It found and the PR fixes: SOS circle text (FittedBox inside the fixed circle), forecast area tiles (grow
  with text, 68 px minimum), forecast header (scrolls within 55 % of the height), AI banner (210 px minimum,
  grows; overflowed by 37 px even on a 320×568 phone at normal text size), species-card photo badges (both
  shrink with ellipsis). Normal-size layout unchanged (tile 68 px, banner 210 px measured).
  BACKEND_PLAN B3.2/B3.7 marked done for PROD-001.
- Checks: new test without the fixes → 5 failures (overflows 8–394 px); with fixes → `flutter test` 341 passed;
  `flutter analyze` → no issues.
- Next: UI-002 (design tokens) or PERF-001 (static analysis).

## 2026-11-25 16:45 UTC — UI-002 part 1: color tokens (Claude)
- UI-001b merged as PR #127 (owner created the PR after GitHub returned 500 to the agent).
- Branch: claude/ui-002-design-tokens (from main)
- Done: `AppTheme.danger` (#C62828), `success` (#2E7D32), `warning` (#B45309); every literal copy of these
  and of the existing tokens (background, dark green, accent orange) in lib/ replaced by the token — 94
  places in 23 files, same values, so no visual change. New `test/design_tokens_test.dart` pins token values
  and fails on a new literal copy in lib/.
- Checks: `flutter analyze` → no issues; `flutter test` → 343 passed (2 new).
- Next: UI-002 part 2 (radii, heading styles, card decoration) or PERF-001.

## 2026-11-25 17:20 UTC — scheduled run: PERF-001 part 1 (Claude)
- Open agent PRs: #128 (UI-002 part 1) — CI running, nothing red.
- Branch: claude/perf-001-static (from main; independent of #128)
- Measured in widget tests (no device):
  - mini-map stickers: 0 map repaints in 60 animation frames → not a hotspot, guard test added;
  - capture thumbnails: 1280×720 frame decoded at full size = 3.69 MB each (×3) → 310×174 = 0.22 MB;
  - pick preview: decode width limited to the box (e.g. 1600×1200 = 7.7 MB → 1173×880 = 4.1 MB at dpr 3).
- Done: `core/image_decode.dart` (cover-safe decode width: short side of a 16:9 frame in either orientation
  still covers the box, never upscales); applied to capture thumbnails and the pick preview; tests in test/perf.
- Checks: `flutter analyze` → no issues; `flutter test` → 346 passed (5 new).
- Next: UI-002 part 2 after #128, or DOC-001.

## 2026-11-25 19:15 UTC — SEC-007 rating ledger concurrency (Codex)
- Baseline: `main` at `9d19985` after Claude UI-002 part 1; branch
  `codex/sec-007-rating-ledger-concurrency`, PR #130.
- Found: `rating_events_apply()` recomputed `users.rating` without a per-user lock. Two independent server
  transactions could both commit ledger events while the last stale user-row update lost one point.
- Regression first: commit `d3be70d`, run `45656240950`; all existing SQL/RLS tests passed and the new
  two-connection `Rating ledger concurrency` step failed on the unfixed trigger.
- Done: migration `20261125191233` locks the `public.users` row before reading the ledger, then recomputes
  the exact sum using a fresh READ COMMITTED snapshot; trigger-function ACLs remain revoked from API roles.
- Checks after fix: commit `bcbd721`, run `45682938812`; migrations, all SQL/RLS tests, the concurrency
  regression, Deno tests/type checks and Security passed. Flutter was unchanged; its CI job was still
  completing when documentation was written and will rerun on the final branch commit.
- Safety: no production query or manual deployment was performed. Merge applies one Supabase migration;
  owner review is required and the PR must not auto-merge.
- Next Codex priority: review the refreshed, green GitHub Actions Dependabot PRs (#3, #22, #23); IOS-001
  remains blocked by macOS and Apple configuration. Claude owns remaining UI-002 and product performance work;
  PERF-001 part 1 merged as PR #129.

## 2026-11-25 19:30 UTC — UI-002 part 2: heading styles (Claude)
- Owner merged #128 (color tokens) and #129 (PERF-001 part 1, after the PROGRESS.md conflict was resolved
  by merging main and keeping both entries).
- Branch: claude/ui-002b-radii-headings (from main) → PR #131
- Done: `AppTheme.appBarTitle` / `AppTheme.heading(size)`; 33 identical Merriweather calls in 22 files
  replaced; 17 special ones (shadow, other color, conditional size) left. Radii and card decoration left on
  purpose (see BACKLOG UI-002).
- Checks: `flutter analyze` → no issues; `flutter test` → 350 passed (2 new).
- Process: agent state now goes in a separate small PR (this one), so task PRs no longer conflict.
- Next: DOC-001 — reconcile NEXT_TASK, BACKEND_PLAN, AUTH_FLOW and DB_SCHEMA with the code.

## 2026-11-25 19:51 UTC — CI-003 artifact action round trip (Codex)
- Baseline: `main` at `13aa529`; branch `codex/ci-003-artifact-roundtrip`, PR #133.
- Found: Dependabot PR #22 did not execute `download-artifact@v8` because its download steps are limited to
  publish jobs, while PR #23 still exposes a stale pre-CI-002 PR ref. The first CI-003 runs also demonstrated
  GitHub Artifact API eventual consistency immediately after a finalized upload.
- Done: added a blocking generated-payload round trip using `upload-artifact@v7`,
  `download-artifact@v8`, immutable `artifact-id`, one bounded five-second retry and byte comparison with
  `cmp`; artifact retention is one day. Reconciled completed SEC-007, OPS-001, PERF-001 and CI-002 statuses.
- Checks: local workflow-permission tests 11/11 and repository guard passed; final push and pull-request runs
  both passed artifact round trip, Deno, Flutter, fresh migrations and Gitleaks.
- Safety: the job generates one text file, receives no secrets, checks out no repository code, calls no
  production service and performs no deployment.
- Rebase/merge status: merged current `main` at `54bbe1e`, retaining both the Claude UI-002 and Codex CI-003
  records. PRs #131 and #132 are merged; DOC-001 remains Claude-owned.
- Next: owner reviews/merges #133; then refresh Dependabot #3/#22/#23 against `main` and assess them separately.

## 2026-11-25 20:45 UTC — CI-003 post-merge action upgrades (Codex)
- Baseline: PR #133 merged as `be5d0dc`. Dependabot #22 had already refreshed itself; #3 and the detached
  stale PR ref for #23 were updated through GitHub's non-force update-branch API.
- Reviewed: #3 changes only `actions/checkout@v4` to `@v7` (23 uses); #22 changes all five
  `download-artifact` uses to v8; #23 changes all eleven `upload-artifact` uses to v7.
- Compatibility: all 28 jobs use GitHub-hosted `ubuntu-latest`; the repository has no `pull_request_target`
  or `workflow_run` trigger affected by checkout v7's fork hardening. Upload v7's optional direct-file mode
  is not enabled. Download v8 keeps its new fail-closed digest-mismatch default.
- Checks: #3, #22 and #23 each finished with zero failures and zero pending checks. Artifact round trip,
  Deno, Flutter, fresh migrations, Gitleaks, data-generator validation and both Android APK runs passed;
  production publication jobs were correctly skipped. Each PR is clean/mergeable.
- Safety: no dependency PR was merged, no production workflow was dispatched, and no force push was used.
- Next: owner reviews and merges #3, #22 and #23 separately. IOS-001 remains blocked by macOS and Apple
  configuration; Claude's DOC-001 subsequently merged as PR #134/#135.

## 2026-11-25 21:10 UTC — scheduled run: DOC-001 (Claude)
- Open agent PRs: none (#131 UI-002 part 2 and #132 state merged; Codex merged #130 SEC-007, #133 CI-003).
- Branch: claude/doc-001-reconcile (from main) → PR #134 (docs only)
- Done: AUTH_FLOW rewritten from code; DB_SCHEMA overview of 42 tables; API/README auth and security
  sections; BACKEND_PLAN §1 marked as a snapshot with «Зараз:» corrections; broken `#home-region` links fixed.
- Checks: claims verified against me.ts, auth_repository.dart, auth-matrix.json, http.ts, v1-guardian; table
  list parsed from migrations; `scripts/dev/local-db/run.sh --no-tests` → 65 migrations applied; pg_class /
  has_table_privilege queries.
- Finding: RLS enabled on 38/42 tables on a fresh DB; four service tables only FORCE, never ENABLE, but have
  no API privileges → SEC-008 for Codex (no current exposure found).
- Next: no ready Claude item left except WEB-001 (blocked on owner, BLK-009). Candidates for the owner to
  confirm: DB_SCHEMA column sections regeneration (DOC-001 residual), PERF-001 device measurements (BLK-010).

## 2026-11-25 22:00 UTC — UI-001c: stress test of the remaining screens (Claude)
- Owner merged #134 (DOC-001) and #135 (state, SEC-008 for Codex).
- Branch: claude/ui-001c-stress-more (from main) → PR #137
- Done: `test/a11y/more_stress_test.dart` — 10 screens × 3 stress cases. Fixed the friend profile at text ×2:
  trophies title (47 px right) and trophy shelf height (6 px bottom; now grows with text, unchanged at normal
  size).
- Checks: new test before the fix → 1 failure; after → 30/30; `flutter analyze` → no issues;
  `flutter test` → 380 passed.
- Next: no ready Claude item; candidates need owner input (WEB-001 / BLK-009, PERF-001 device timings /
  BLK-010) or new fakes (map, camera, compass stress tests).

## 2026-11-26 00:55 UTC — scheduled run: UI-001d hike stress test (Claude)
- Open agent PRs: none (#137, #138 merged; Codex merged #136).
- Branch: claude/ui-001d-stress-hike (from main) → PR #139
- Done: `test/a11y/hike_stress_test.dart` — 4 hike states × 3 stress cases with the existing FakeHikeDevice
  (the test disposes its container so hike timers do not outlive it). Fixed the hike card: «Я вдома» moves to
  its own full-width row above text ×1.2, so «Додому» is no longer clipped (5.7 px); normal size unchanged.
- Checks: new test before the fix → 1 failure; after → 12/12; `flutter analyze` → no issues;
  `flutter test` → 392 passed.
- Next: remaining uncovered screens need new fakes (map, camera); otherwise waiting for owner direction
  (WEB-001 / BLK-009, PERF-001 device timings / BLK-010, radius roles for UI-002).

## 2026-11-26 04:55 UTC — scheduled run: DOC-001b (Claude)
- Open agent PRs: #139 (UI-001d) — all checks green; #140 (state) — docs only. Nothing red.
- Branch: claude/doc-001b-db-schema (from main) → PR #141 (docs + local dev script)
- Done: DB_SCHEMA «Таблиці 2026-11» — columns, keys, RLS and policies of the 21 tables added since September,
  generated from a fresh local DB; generator `scripts/dev/local-db/describe_tables.py`.
- Checks: `scripts/dev/local-db/run.sh --no-tests` → 65 migrations; generator output reproducible.
- Note: this entry extends the open state PR #140 instead of opening another one (avoids PROGRESS conflicts).
- Next: waiting for owner direction (WEB-001 / BLK-009, PERF-001 device timings / BLK-010, UI-002 radius roles).

## 2026-11-26 — UI-003 part 1: labels and tap targets (Claude)
- Branch: claude/ui-003-a11y-labels (from main) → PR #142
- Done: guidelines test (labeled tap targets, 48 px Android targets) on 12 screens; fixed gallery photo
  labels, search clear tooltips, 40 px buttons (friends actions, SOS refresh, offline download/ok, twin
  «Відкрити», wave-alert close, candidate «Відкрити в довіднику»). One documented exemption.
- Checks: `flutter analyze` → no issues; `flutter test` → 404 passed (catalog test now scrolls to the card).
- Owner decision needed: text contrast below WCAG AA on muted text (UI-003 part 2).

## 2026-11-26 — UI-004: one design system (Claude, owner request)
- Owner: contrast, style, fonts — one consistent product across all tabs.
- Audit: 17 screens screenshotted with real fonts; fonts were fetched from Google at runtime (offline
  first launch fell back to Roboto, faux bold), 19 alpha levels of muted text (contrast 2.3–3.9),
  26 font sizes, two card styles.
- PR #144 (part 1): bundled fonts (scripts/fonts/build.py, OFL), AA colors, component themes, contrast test.
- PR #145 (part 2): shared AppCard/AppTile/SectionTitle on all tabs, heading roles, text scale, radii.
- Checks: `flutter analyze` → no issues; `flutter test` → 406 passed (both PRs); before/after screenshots.
- Merge order: #142 → #144 → #145.
- PR #146 (part 3, owner request): brand tile icons in profile/settings, lighter profile hero.

## 2026-11-26 08:40 UTC — scheduled run: state only (Claude)
- Open agent PRs: #144, #145, #146 — checks green (#146 run includes the code of #144 and #145).
- No new task: the UI-004 residual touches the same files as the three open PRs (would only conflict);
  other items wait for the owner (WEB-001 / BLK-009, PERF-001 device timings / BLK-010).
- Fixed agent state: the previous state commit (branch claude/agent-state-ui001d, never merged) had picked up
  generated screenshots under flutter_client/tool/screens/out/; this PR carries only docs/agent changes.

## 2026-11-26 10:10 UTC — OPS-002 outage fix (Claude, owner report)
- Owner: app shows «Сервіс тимчасово недоступний» with working internet.
- Root cause reproduced on a fresh local DB: ip_rate_limit endpoint CHECK rejected all v1-* names; with
  SEC-003 fail-closed every request got 503.
- PR #148 merged and deployed (Deploy to Supabase run 109 green; remote history has 20261126100000).
  Live check from the agent is impossible (Supabase host blocked by the session network); owner asked to
  press «Повторити» in the app.
- Follow-up audit of all list CHECK constraints vs values written by v1 code: no other mismatch.

## 2026-11-26 — owner session: B2.4, B3.4, B6.1, B3.11 (Claude)
- #151 B2.4: forecast rules filtered by catalog edibility (edible / conditionally edible) + tests.
- #152 B3.4a server (PATCH / DELETE v1-picks/{id}, public weekly limit by `published_at`) → #153 B3.4b card
  actions → #156 «Відкрити в Google Картах» (owner chose this instead of a data download button).
- #154 B6.1: owner decision — no export button (security); SQL `export_user_data` for support requests only.
- #155 B3.11: «Знайшли?» after «Я вдома»; server finds the link to a viewed area forecast or a guardian hike;
  place not stored; +2 after 24 h (cron), 1/day, trust score.
- Also fixed: «Я вдома» on the return screen did not finish the hike for the Guardian (now shared `finishHike`).
- Checks per PR (local): Deno 593–609 passed, deno check 0, Flutter 409–413 passed, all SQL tests on a fresh DB.
  CI green on #151–#155 at 12:35 UTC; #156 running.
- Owner: B3.10 needs a design session first (BLK-013).

## 2026-11-26 12:35 UTC — scheduled run: B3.8a (Claude)
- Branch / SHA: claude/b3-8a-confirm-by-find (stacked on #155) — PR #157.
- Done: confirmation of a public pick by a reply find (ADR-019 §19.5): `reply_to` on create, `can_confirm_pick`
  before / `confirm_pick` after creation (≤ 200 m from the exact place, EXIF verified, pair limit 3 / 30 days,
  ≤ 2 attempts per pick so the fuzzed place cannot be probed), verified after 1 (twin_alert: 2), +3 / +2 points,
  card «Підтвердили N грибників».
- Checks: `deno test` → 609 passed; `deno check` → 0; `scripts/dev/local-db/run.sh` → all 20 SQL tests passed;
  Flutter/OpenAPI contract → 18 valid.
- Next: B3.8b (app) after #157.

## 2026-11-26 16:35 UTC — scheduled run: state only (Claude)
- Open agent PRs: #151–#158, all checks green (#156 and #157 runs finished green after the previous entry).
  Nothing merged since 12:35 UTC.
- No new task: B3.8b (app) changes the pick card that #153 / #156 change and needs #157 — starting it now would
  only create conflicts. Other ready Claude items are lower priority (B2.5 / B3.5, B9.4–B9.6) or wait for the
  owner (B8 scope, B3.10 / BLK-013). Next run: B3.8b once #153, #156 and #157 are merged.

## 2026-11-26 evening — owner session (Claude)
- Merged and deployed (Deploy to Supabase runs 113–118 green): #151 B2.4, #154 B6.1, #155 B3.11, #156 Google Maps,
  #157 B3.8a, #158 state, #159 WEB-001, #160 old web API removal (deploy log: «Deleted catalog / me / picks»).
- Owner decisions: no data-download button (security) → SQL export on request; remove everything not used by the
  Flutter app (Vercel, web-guardian, legacy/, HTML, old API); B3.8b with a mock-location check.
- Conflicts resolved on #151 (BACKEND_PLAN rows) and #157 (picks-map tests); fresh merges to drop the old Vercel status.
- #163 B3.8b: «Я теж знайшов тут» (server shows the button only when allowed) + `location_mocked`; checks: Deno 554,
  Flutter 424, all SQL tests; CI green.

## 2026-11-26 20:35 UTC — scheduled run: B6.1 follow-up (Claude)
- Branch claude/b6-1b-export-feedback — PR #164: export_user_data + trip_feedback, feedback_trust,
  pick_confirmations, my_picks_confirmed (no foreign coordinates, no confirmer identity).
- Checks: `scripts/dev/local-db/run.sh` → all 23 SQL test files passed (export_user_data.sql +4 checks).
- Open agent PRs: #163 (green), #164, this state PR. Next: B3.12 after #163 (moderation policy — owner).

## 2026-11-27 00:35 UTC — scheduled run: B9.4a share a private pick (Claude)
- Sync since the last run: owner merged #163 (B3.8b), #164, #165 (state), #166–#170 (B3.10: ADR-023, v1-quiz,
  module 1 v1 → v2, «Навчання» screen); deploys green (Deploy #124 for #170). Open: #171 (15 questions,
  3 per topic — owner decision 27.11).
- Branch claude/b9-4a-point-shares — server part of B9.4 per ADR-021 §21.5: `point_shares` + RLS (owner and
  recipient read), `share_pick` / `revoke_pick_share` / `picks_shared_with_me`, map and card show a friend's shared
  pick exactly with «Від @нік»; unfriend/block revokes for good (trigger); public/deleted pick — share inactive;
  20 recipients max. Endpoints: POST/DELETE `v1-picks/{id}/shares[/{friend_id}]`, GET `v1-picks/shared`;
  own private card gets `share` action and `shared_with`.
- Checks: local DB — all 28 SQL test files passed (new point_shares.sql); Deno — 571 passed, `deno check` clean;
  OpenAPI model contract and auth matrix scripts pass. Flutter not run (no client change; the app ignores the new
  `share` action until B9.4b).
- Merge order: #171 before this PR (migration 20261128130000 must come after 20261128110000/120000).
- Next: B9.4b — app screens (pick friends, «Від @нік» on the map, «Поділились зі мною» list).

## 2026-11-27 — UI-005: quiet forest backdrop around the region map (Codex)
- Owner request: keep the region map at exactly the current size, slightly reduce the empty surrounding
  space, use the first pale forest-map concept and make its mushrooms smaller.
- Initial PR: `codex/ui-map-forest-backdrop` / `accc8b8` / #174 (merged). Physical Android verification
  after reinstall showed no visible backdrop: the implementation depended on PMTiles outside the region,
  where no useful texture was present, and symbol collision could hide the mushroom decorations.
- Follow-up: `codex/ui-005-backdrop-render-fix` / `a8ebc02` / #176. A bundled pale forest map with small
  mushrooms is rendered to a 768×768 offline raster. A transparent Web Mercator cutout leaves the exact
  Home Region and live map untouched; the raster is below the border and functional overlays, has no hit
  target, disappears above zoom 9.5, and retains a sage fallback on decoding failure.
- Preserved: `regionPadding`, `fitRegion`, camera bounds, private coordinates, map interactions and all
  server/API behavior are unchanged.
- Checks: `flutter analyze` — no issues; focused basemap/camera tests — 13 passed; full `flutter test` —
  430 passed; generated-PNG pixel/size regression — pass; `git diff --check` — pass.
- Residual: install the APK produced by #176 CI and confirm final visual balance on a physical Android
  device; Flutter unit tests cannot render the MapLibre native platform view.
- Claude boundary: B9.4b remains Claude work after the merged B9.4a server part; this PR does not touch it.

## 2026-11-28 — UI-005: continuous backdrop while panning (Codex)
- Owner's Android screenshots after merged #176 confirmed a remaining defect: the finite georeferenced
  raster revealed oversized, sparse pieces of its composition when the region was moved aside.
- Branch / code commit / PR: `codex/ui-005-backdrop-texture-fix` / `fda11f4` / #184.
- Replaced the finite raster source with a 512×512 MapLibre `fill-pattern` on `app_mask`; it now covers the
  whole outside-region surface without an image edge. The quieter pattern uses irregular small forest
  parcels, fine contours, evenly distributed trees and small outlined mushrooms.
- Preserved: map viewport, camera, `regionPadding`, Home Region geometry, coordinates, controls and all
  server/API behavior. The pattern is non-interactive, below overlays, hidden above zoom 9.5 and keeps the
  sage fallback.
- Checks: `flutter analyze` — no issues; focused basemap/camera tests — 13 passed; full `flutter test` —
  439 passed; 512×512 power-of-two/size/non-flat PNG regression — pass; `git diff --check` — pass.
- Residual: physical-device visual confirmation using the APK produced by #184 CI.
- Claude boundary: open #181–#183 do not touch the Flutter map files; no Claude work was duplicated.

## 2026-11-28 — UI-005: richer quiet forest backdrop (Codex)
- Owner approved the continuous pattern from merged #184 and requested more environmental variety without
  increasing its visual weight: more mushrooms, rivers, lakes, meadows and related forest details.
- Branch / initial code commit / approved-art commit / PR: `codex/ui-005-backdrop-details` / `79896a2` /
  `5d4dc49` / #189.
- The owner rejected the initial vector draft as abstract spots and lines. After preview-only iteration, the
  owner approved a clearer watercolor direction: recognizable mixed pine/oak/birch groves, grassy meadows,
  a blue-green river, two reed-lined lakes, a dotted trail, wildflowers and small mushrooms.
- Replaced runtime SVG rendering with direct loading of an optimized 512×512 indexed PNG (172,147 bytes),
  reducing style-load work while keeping the same roughly 1 MiB decoded GPU texture. The illustration is
  decorative context, not a geographic claim or navigation layer.
- Preserved: the 512×512 repeat scale, MapLibre mask/layer ordering, camera, `regionPadding`, region geometry,
  coordinates, controls, offline fallback and zoom cutoff. No server, API or production behavior changed.
- Regression: asset-content test checks sufficient water, forest and warm-accent pixels in the bundled PNG.
  Checks: `flutter analyze` — no issues; focused basemap/camera tests — 14 passed; full `flutter test` —
  452 passed; 2×2 rendered-tile inspection and `git diff --check` — pass.
- Residual: inspect the follow-up APK on a physical Android device because widget tests cannot render the
  native MapLibre platform view.
- Claude boundary: the open Claude work reviewed before editing did not touch the map backdrop files.

## 2026-11-29 — UI-005: unified palette and lighter map backdrop (Codex)
- Owner feedback after merged #189: the illustrated backdrop was readable, but its palette felt separate from
  the functional map and the Map tab had visible lag. Branch / code commit / PR:
  `codex/ui-005-backdrop-palette-perf` / `8cd98f7`, `d7f0cd8` / #191.
- The first follow-up muted the whole image and lowered opacity; the owner correctly rejected it as a fogged
  version rather than a real palette change. The correction repaints the elements into a fixed 27-color set:
  basemap off-white land, effective MapLibre forest greens, blue-grey water and warm road/path accents. Pattern
  opacity is 1.0, so there is no translucent white veil.
- Reduced the indexed PNG from 512×512 / 172,147 bytes to 256×256 / 26,596 bytes. Pixel ratio 0.5 preserves
  the same logical 512 px repeat while decoded RGBA texture memory falls from 1 MiB to 256 KiB (-75%); cached
  asset bytes also avoid repeated bundle reads after style reloads.
- Preserved: camera, region size, `regionPadding`, coordinates, MapLibre layer order, zoom cutoff, offline
  fallback, API and server behavior.
- Regression now rejects every asset color outside the approved basemap palette and rejects any opacity below
  1.0. Checks: `flutter analyze` — no issues; backdrop tests — 9/9; full `flutter test` — 452/452;
  `git diff --check` — pass. Local APK build unavailable because the runtime has no Android SDK; CI owns it.
- Residual: the background-specific memory/decode reduction is deterministic, but total Map-tab jank requires
  frame-time profiling on the owner's physical Android device after installing the #191 APK.
- Claude boundary: #190 is documentation-only and does not touch the map implementation; PERF-001 remains
  Claude-owned, including broader device profiling beyond this background-specific change.

## 2026-11-27 04:35 UTC — scheduled run: B9.4b share a pick — app (Claude)
- Sync: owner merged #171 (15 questions by topic), #172 (B9.4a server), #173 (module 2 «Ліс і гриб»);
  Deploy #125–#127 green. No open agent PRs; CI nothing to fix.
- Branch claude/b9-4b-share-app: card of own private pick — «Поділитися з другом» (server-driven `share`),
  friend picker (friends from v1-friends, already-shared excluded, up to 20), «Бачать N друзів» list with
  «Прибрати» per friend; friend's shared pick — «Від @нік», exact place, only «Відкрити в Google Картах»;
  map marker with a gift badge; Profile → «Точки від друзів» (GET v1-picks/shared).
- Checks: `flutter analyze` — no issues; `flutter test` — 433 passed (new share_pick_test.dart, 5 tests);
  OpenAPI model contract — valid. Server unchanged.
- Next: module 3 «Погода, сезони, хвилі» after the owner reads module 2; B3.12 still needs the moderation policy.

## 2026-11-27 — owner session: heatmap removed (Claude)
- Owner decision: no heatmap at all (empty at start, locked for most users, lags and crowds people into the same
  spots; the forecast already answers «where to go»). Closed #178 and #179 unmerged with a comment; recorded as
  ADR-010 §10.7; BACKEND_PLAN B3.5 struck out; BACKLOG item marked REMOVED. Nothing to revert on main.

## 2026-11-27 16:35 UTC — scheduled run: red CI on #177 (Claude)
- «Migrations apply on a fresh database» failed on one of two runs of the same commit: runner port 54322 already in
  use («address already in use»), the DB never started — infrastructure, not code (the PR touched only Flutter).
  Re-ran the failed job only (no empty commit); green. Owner merged #177 (34 passport stickers) and #180 (heatmap
  removed).

## 2026-11-27 20:35 UTC — scheduled run: SEC-008 RLS on four service tables (Claude)
- No open agent PRs; Claude-zone items left are owner-gated or large (B3.12 moderation policy; B9.6 spores have
  nothing to spend on yet — avatars unlock by level only). SEC-008 (Codex zone) ready since 2026-11-25 and untouched
  ~48 h — taken under the BACKLOG rule.
- Branch claude/sec-008-rls-service-tables: migration 20261128160000 — ENABLE ROW LEVEL SECURITY on forest_polygons,
  guardian_push_tokens, guardian_tick_log, user_push_tokens (they had only FORCE). Checked: postgres (owner, DEFINER
  functions) and service_role have BYPASSRLS — nothing changes for them even with FORCE; anon/authenticated have no
  grants already. SQL test rls_every_public_table.sql: every public table has RLS (fails without the migration and
  names the four tables), service_role still reads them, authenticated cannot.
- Checks: local DB — 81 migrations, all 29 SQL test files passed. No Deno/Flutter change.

## 2026-11-28 00:35 UTC — scheduled run: B0.8 integration run of real v1 handlers (Claude)
- #181 (SEC-008) green, waiting for the owner. B0.8 (Codex zone) ready since 2026-11-26, untouched ~48 h — taken.
- Branch claude/b0-8-integration: workflow integration.yml — `supabase start -x studio,imgproxy,realtime` (all
  migrations, Auth, REST, Storage, Edge Runtime), `supabase functions serve`, then scripts/ci/integration/v1-smoke.ts:
  guest (anonymous sign-in) + registered user (admin API), real calls through the real rate limiter, RLS and SQL:
  regions, app-config, me + onboarding PATCH, picks map/species/shared, friends, analysis, quiz overview +
  practice attempt (15 questions), guest 403 / no token 401. No external networks.
- Separate workflow on purpose: the full stack takes minutes and can fail for infrastructure reasons (see the
  port-in-use flake on #177), so it does not gate deploy yet; move into test.yml when it has been stable.
- Checks: `deno check` of the script — clean; the workflow itself is verified only by its first CI run on the PR
  (no Docker/Supabase CLI in the agent sandbox).

## 2026-11-28 04:35 UTC — scheduled run: B9.5a invites server (Claude)
- #181 (SEC-008) and #182 (B0.8, integration run green on its second attempt) wait for the owner.
- Branch claude/b9-5a-invites (ADR-021 §21.4 decided; spores part waits for B9.6): migration 20261128170000 —
  `referral_codes` (8 chars without 0/O/1/I), `referrals`, `my_referral_code`, `redeem_referral` (14-day window,
  once, not own, not blocked; guests allowed), `referral_make_friends` (account → friends at once, guest → after
  sign-in), cron `award_due_referrals` (+10 rating to both after the invitee's first hike — closed «Я вдома» or a
  «Знайшли?» answer; inviter at most 5). rating_events reason 'referral' + unique (user, invitee).
  Endpoints: `GET v1-friends/invite` (code, Play-only link `referrer=ref%3D<CODE>`, label); `PATCH v1-me
  {referral_code}` — never breaks onboarding (200 with `referral: {applied, label}`).
- Checks: local DB — 29 SQL test files passed (new referrals.sql); Deno — 577 passed (new referrals.test.ts),
  `deno check` clean; OpenAPI contract and auth matrix pass.
- Merge order: #181 (migration 20261128160000) before this PR (20261128170000).

## 2026-11-28 08:40 UTC — scheduled run: red CI in agent PRs (Claude)
- #183: `referrals.sql` failed in CI — `service_role` may not UPDATE `auth.users` there (local DB grants it).
  The «guest signed in» step now runs after `RESET ROLE`. Reproduced locally by revoking the grant inside the
  transaction: the old test fails with the same error, the new one passes.
- #182: workflow-permissions guard expected 17 workflows; `integration.yml` is the 18th (`contents: read` only).
  Count updated; `node --test scripts/ci/*.test.mjs` — 34 passed.
- #181 green, unchanged.

## 2026-11-28 — owner request: passport sticker gaps (Claude)
- Audit of all 437 «Швидка картка» rows: 93 had no drawn sticker. Rules fixed with existing art (bullet keys
  «• Ніжка», «Складочки» → folds, compound colours take the last part, «здебільшого» ≠ white, буріє/стружка/охряний,
  bruising stems) — 80 left. Rules for 18 not-yet-drawn stickers are in code (`passportStickerRule`), with safe
  fallbacks; misleading shapes (morel, oyster, bracket shown as a plain cap) now fall back to the schema.
- Prompts for the 18 stickers: docs/assets/passport_stickers.md. Checks: flutter analyze clean, flutter test 440 passed.

## 2026-11-28 — owner request: passport stickers set 4 (Claude)
- 18 stickers from the owner (prompts 35–52 after #185): plain/colored/hollow/side/granular stem, red cap without
  flakes, grey cap, three funnel caps, morel, false morel, oyster, bracket, puffball, coral, puffing spores, yellow
  flesh. Same processing (alpha cleanup, crop, 256 px WebP, 7–23 KB each). The four with a «glow» had it only in RGB
  under alpha 0 — nothing visible.
- `stem_colored` now needs a named colour (or «одного кольору з шапкою»); «Кільце відсутнє» keeps the schema.
- Catalogue audit: rows without a drawn sticker 7 → 6 of 437 (49 distinct stickers in use).
- Checks: flutter analyze clean, flutter test 440 passed.

## 2026-11-28 12:35 UTC — scheduled run: B9.5b invites — app (Claude)
- No open agent PRs (#183, #185, #186 merged). Took B9.5b (ready after B9.5a).
- Branch claude/b9-5b-invites-app: «Друзі» → «Запросити друга»: code, QR of the Google Play link, «Поділитися
  посиланням», «Скопіювати посилання», bonus label and counts — all from `GET v1-friends/invite`.
- Play Install Referrer (package play_install_referrer, BSD; QR — qr_flutter, BSD): once after entering the main
  tabs the app reads `ref=<CODE>` and sends `PATCH v1-me {referral_code}`; the server's label is shown as a
  snackbar. Normal installs and rejected codes are marked checked; offline is not (retried next launch). iOS / no
  Google Play — nothing happens. Server rules (14 days, own code, guests) unchanged.
- Checks: flutter analyze clean; flutter test 449 passed (new invite_test.dart: referrer parsing, once-only,
  offline retry, rejected code, screen, error; friends_test: entry tile). APK build — CI only (no Android SDK here).

## 2026-11-28 — owner request: passport stickers by mushroom shape (Claude)
- Full re-audit of 437 «Швидка картка» rows, also rows that had a sticker: coral «Гіменофор: гладенький» showed gills;
  coral / morel / false morel stem and flesh showed a capped mushroom; chanterelle, two suillus — white flesh instead
  of yellow; «пекучий сік» (lactarius vellereus) — no milk sticker.
- `passportBody` reads the unusual shape from the whole card; stem/flesh/underside follow it. Flesh colour = the first
  named. Every row now has a rule; 9 new stickers wait for art (prompts 53–61 in docs/assets/passport_stickers.md),
  until then schema or the coral/puffball sticker.
- Checks: flutter analyze clean, flutter test passed.
- Owner sent 8 of the 9 (all but `flesh_brain`, the false morel cut): same processing, wired in. Rows without a
  drawn sticker: 2 of 437 (false morel stem and flesh — schema until the drawing arrives).
- `flesh_brain` (false morel cut) arrived and is wired in: every one of the 437 rows now has a drawn sticker.

## 2026-11-30 — UI-006: contained Home Region camera and clearer border (Codex)
- Owner reported that the region could be lost by panning and that its 2 px border disappeared against the
  topographic map. Branch / code commit / PR: `codex/ui-006-map-camera-border` / `9158f72` / #192.
- The app uses MapLibre rather than FlutterMap. Its native `cameraTargetBounds` constrains only the camera centre,
  so passing the raw region bbox did not constrain the visible viewport. Added a Web Mercator calculation of the
  valid centre bbox from the server-provided region bounds, viewport size, `regionPadding` and current zoom.
- The constraint is recalculated only on camera idle after pinch-zoom, avoiding per-frame Flutter rebuilds. Existing
  fit zoom remains the minimum (the whole region fills the useful screen area) and z17 remains the maximum.
- Replaced the single 2 px line with a screen-stable pale 6 px halo plus a dark-green 3.25 px inner line; the
  illustrated backdrop is inserted below both border layers.
- Checks: `flutter analyze` — no issues; focused camera/style tests — 17/17; full `flutter test` — 455/455;
  `git diff --check` — clean.
- Security/API: no Supabase, authorization, API, coordinates or stored geometry changes. Residual: native MapLibre
  gestures and final border balance need confirmation on the owner's physical Android device.
- Claude boundary: #190 is documentation-only and does not touch the map; broader device profiling remains
  PERF-001 and Claude-owned.

## 2026-12-02 08:35 UTC — scheduled run: B2.5 forest summary (Claude)
- Owner decision BLK-016 (no community counts) made B2.5 ready. The map's forest card already showed type, age and
  area (source hidden by PO 2026-11-14). Added «Зараз у сезоні в такому лісі»: up to 3 edible species from the
  bundled catalogue whose trees match the forest and whose season includes this month (never poisonous, B2.4); tap —
  catalogue page. «Прогноз для цього місця» opens area analysis centred there — a forecast is only for an analysis
  area (ADR-015), so the card itself shows no forecast and no server call (works offline).
- Branch claude/b2-5-forest-summary. Checks: flutter analyze clean; flutter test 459 passed (new
  forest_summary_test.dart). Plan/backlog status for B2.5 is in PR #190 (avoids two PRs editing the same lines).

## 2026-12-02 — B9.6a: «спори» — ланцюжки нарахувань (Claude)
- Owner: «Спори беремо… довести логіку і зробити задачі», «Тоді починай задачі b9», then (after review of the first
  version) «мінімізувати ризики… чіткі ланцюжки, де кінець — зарахування» and «переробляй #197 на ланцюжки з цими
  порогами». Branch claude/b9-6a-spores-ledger, PR #197 (reworked before merge; nothing was deployed).
- First version awarded from triggers on hikes/user_trophies/rating_events in the same transaction (a failure could
  block closing a hike) and could be farmed (30 min at home = +15/day). Rework, migration `20261202120000_spores_ledger.sql`:
  no triggers on business tables; cron `process_reward_claims` (every 10 min) discovers events (accounts only, only after
  `reward_rules.starts_at`), creates `reward_claims` (one per user/kind/event) and walks `reward_chain(kind)` step by step
  (`reward_step` → pass / wait / fail with the step as reason), hold, then `reward_award` (user-row lock, daily cap
  re-check, ledger insert — unique). Each claim in its own subtransaction; a failing claim records `last_error` and stays.
  `reward_rules` (amount, cap, hold, thresholds, enabled) — change without deploy; `revoke_reward_claim` — negative entry.
- Chains (PO thresholds): safe hike +15 (home without alert/SOS, 30 min–16 h, ≥ 1 km and ≥ 10 GPS points, ≤ 7 km/h,
  1/day, hold 2 h); checklist +3 only after that hike was awarded; trophy +5 (hold 72 h, re-check: stats metrics via
  trophy_stats, find metrics — no find valid at earn time deleted/rejected; 2/day); referral +50 both (invitee's safe
  hike awarded, inviter < 5, hold 24 h). Rating points stay as they are (separate task to move them onto chains).
- API: `GET v1-me?spores=1` → balance, journal, pending (with «нарахується після HH:MM»), rejected with reason, earn list
  from rules; guest 403. Docs: `docs/REWARD_CHAINS.md`, OpenAPI.
- Checks: local SQL tests 31/31 files, incl. new `reward_chains.sql` (every step's rejection, full chains, hold, caps
  incl. waiting for an earlier claim, kill switch, start date, guest, revoke, rerun idempotency, expiry, error isolation,
  access); mutation check — disabling the speed step or the daily cap makes the test fail. Deno 590 passed; deno check
  v1-me clean. Next: B9.6b shop on the server (spending = negative ledger entries).

## 2026-12-03 — B9.6b: «Лавка» на сервері (Claude)
- Owner: «Бери» (B9.6b after #197). Branch claude/b9-6b-shop (on top of claude/b9-6a-spores-ledger — merge #197 first).
- Migration `20261203100000_spores_shop.sql`: `shop_items` (kind: profile_bg / trophy_shelf / pick_marker / share_card,
  price, season months, enabled), `user_items` (bought forever), `user_equipped` (one per kind; FKs allow only own items
  of that kind). First catalogue of 19 items at §21.6.1 prices, all `enabled = false` until art exists (B9.6d).
  `shop_buy` — a chain like the accruals: account → on sale → in season → not owned → enough spores → one transaction
  (user-row lock, negative ledger entry `shop` unique per item, item, equipped). `shop_equip` (null = standard),
  `my_shop`. Ledger reason `shop` added. Album packs and gifts are B9.6e (open questions in #190).
- Edge Function `v1-shop` (user_jwt, rate limit 30): GET groups with statuses («Вибрано», «У продажу: грудень–лютий»,
  «Бракує 20 спор»), guest views only; POST buy/equip with 402 not_enough_spores, 409 already_owned / out_of_season /
  not_owned, 404 item_not_found, 403 for guests without a DB call. Auth matrix, AUTH_FLOW, OpenAPI, integration smoke.
- Checks: local SQL tests 32/32 files incl. new `spores_shop.sql`; Deno 598 passed; deno check of all functions,
  tests and the smoke script clean; auth-matrix and Flutter/OpenAPI contract scripts valid. Next: B9.6c app screens.

## 2026-12-02 12:50 UTC — post-deploy check of #197/#198; OPS-003 Production Smoke Test (Claude)
- Owner: «Перевіряй» after merging #197 and #198 (scheduled run 12:34 folded into this cycle). Deploy of 7f43443:
  tests, migrations (85 applied, incl. 20261202120000 and 20261203100000, no pending), all 17 functions incl. new
  `v1-shop` deployed; Integration (real v1 handlers) and Security green.
- Production Smoke Test (workflow_dispatch, last green 2026-10-11) failed before checking any function: «Ensure test
  user exists» — `jq: Cannot iterate over null`. Diagnostic run on branch claude/smoke-test-keys: keys fine
  (publishable/secret present; create → 422 already registered), but Auth admin list users → 500 «Database error finding
  users». Cause: migration 20260912000013 inserted the demo user into auth.users with only `id`, so text columns GoTrue
  scans as strings are NULL.
- Fix (PR): migration `20261203110000_auth_users_null_strings.sql` — NULL → '' only in those Auth text columns (what
  Auth itself writes); nothing deleted (demo user and Guardian v0 data stay — BLK-009). Regression test
  `auth_users_null_strings.sql` (fails when a NULL is put back). Smoke workflow: new keys first (legacy fallback), Auth
  errors shown as status + code without secrets, and read checks of `v1-me?spores=1` and `v1-shop`.
- Checks: local SQL tests 33/33 files; workflow-permissions guard valid. Production smoke can be re-run only after this
  migration is deployed (merge → deploy → dispatch). #190: merged main, conflict in PROGRESS resolved, B9.6a/b marked
  done, chains added to ADR-021 §21.6.1.

## 2026-11-28 16:35 UTC — scheduled run: owner decisions recorded in BLOCKERS (Claude)
- Open agent PR #188 (passport stickers by shape) — CI green, waiting for the owner.
- Remaining Claude-zone items all need an owner decision, so this run records them instead of guessing:
  BLK-014 (B3.12: who confirms a report — the reviewer group no longer exists), BLK-015 (B9.6: spores have nothing
  to buy since the avatar constructor was removed), BLK-016 (B2.5: the 7-day pick count repeats the heatmap concern).
  Each has options and a recommendation; BACKLOG statuses point to them. Docs only, no code.

## 2026-11-28 20:35 UTC — scheduled run: backlog statuses reconciled, BLK-017 (Claude)
- Open agent PRs: only #190 (docs). #188 merged. No free backlog item: B3.12/B9.6/B2.5 wait for BLK-014–016, quiz
  modules wait for the owner, B3.0b deletes user files (now BLK-017 with a dry-run proposal).
- Reconciled stale statuses in BACKLOG/BACKEND_PLAN: SEC-008 (#181), B0.8 (#182), B3.10 (#171, #173), B9.5 (#183,
  #187) — added to PR #190 to avoid two docs PRs editing the same files. Docs only.

## 2026-12-02 00:35 UTC — scheduled run after a worker outage (Claude)
- The session worker kept restarting from 2026-11-29 08:35 to 2026-12-02 00:35 UTC: 16 scheduled runs queued and
  none executed; processed now as one run (no catch-up burst), like BLK-012.
- Codex merged #191–#193 meanwhile. #190 (this branch) conflicted only in PROGRESS.md — merged main, kept all
  entries. No free backlog item: B3.12/B9.6/B2.5/B3.0b wait for BLK-014–017. Docs only.

## 2026-12-02 — owner decisions on BLOCKERS (Claude)
- BLK-014: no reports on picks while there is no moderation — B3.12 postponed. BLK-016: drop the 7-day pick count —
  B2.5 ready without community data. BLK-015: owner wants more spore ideas (proposal in chat). BLK-017: owner asked
  for details (explained in chat). Recorded in BLOCKERS, BACKLOG, BACKEND_PLAN (PR #190).

## 2026-12-02 — owner: spores taken, auto-deletion started with Codex (Claude)
- Spores: logic written as ADR-021 §21.6.1 (shop items and prices, season sticker album with guaranteed progress and
  1:1 duplicate trades between friends, accruals from existing events) and split into B9.6a–f in BACKLOG.
- B3.0b: Codex #196 merged/deployed — daily dry run of drafts > 72 h, aggregates only, no deletion. Deleted-pick and
  deleted-account photos not covered yet — noted in BLK-017 and BACKLOG. Docs only (PR #190).

## 2026-12-02 13:00 UTC — OPS-003 closed: Production Smoke Test green (Claude)
- After #199 deploy (86 migrations): Auth admin list users → 200, sign-in OK, v1-me 200; next failure v1-guardian →
  409 profile_required — the smoke user predates nicknames. Smoke workflow now sets a handle once if missing (as the
  integration test does) and prints the error code on failure.
- Run from branch claude/smoke-test-handle (run 46885189614) — all green on production: v1-me, v1-guardian,
  v1-me?spores=1, v1-shop → 200; public safety config 200; protected endpoints, webhook and internal tick → 401 without
  valid credentials; retired functions → 404.

## 2026-12-02 — B9.6c: «Магазин» і «Спори» в застосунку (Claude)
- Owner: «починай з B9.6c, … в формі магазину, натискаєш на кнопку "магазин" і товари, які лежать на полицях, які
  можна купити за спори». Branch claude/b9-6c-shop-app.
- Profile: tile «Магазин» (new brand icon `shop.svg`) after the trophy showcase; for guests — in «Ще».
- `ShopScreen`: purse (balance, «Як заробити» → «Спори»), one oak cabinet per kind (same oak as the trophy
  showcase: `TrophyShowcase` + `OakShelfPlank`), goods standing in rows on shelves with paper price tags in spores
  («Вибрано» / «Ваше» for owned), out-of-season goods dimmed with a lock. Tap → sheet: buy («Купити за 60 спор»),
  select, back to standard, or the server's reason («Бракує 20 спор» + «Як заробити спори»); server errors (402 etc.)
  shown in the sheet. Guests look only. Nothing on sale yet (all items disabled until art) → an empty cabinet with
  «Полиці поки порожні…». Each good is its own screen-reader node with title, status and price.
- `SporesScreen`: purse, «Нараховується» (after checks and hold), «Як заробити» (from server rules), history,
  «Не зараховано» with the reason. Goods are drawn as kind icons until pictures exist (B9.6d).
- Server: user-visible «Лавка» → «магазин» (owner's word): history label «Покупка в магазині», messages.
- Checks: flutter analyze clean; flutter test 469 passed (new `shop_test.dart`, 10 tests); Deno 598 passed;
  gallery screenshots `22_shop`, `23_spores` with real fonts.

## 2026-12-02 — B3.0b stage 2: guarded Storage deletion prepared, PR #204 (Codex)
- Branch `codex/b3-0b-stage2-deletion` (implementation commits `1275a0a`, `bc5d647`) extends #196 without activating
  production deletion. A singleton server-only
  config defaults to `dry_run`; the HTTP request cannot select `delete`. Thresholds are 72 h for abandoned drafts
  and ownerless objects, 30 days for photos of soft-deleted picks, and at most 500 successful deletions per run.
- `v1-photo-cleanup` accepts only exact `<uuid>/<uuid>.(jpg|png|webp)` and `picks/<uuid>.(jpg|png|webp)` paths,
  classifies drafts/deleted-pick photos/orphans, never deletes a draft referenced by any pick, and rechecks for a
  live pick reference immediately before every `Storage.remove`. A failed removal is counted and does not stop later
  candidates. Reports/logs contain aggregate counters and bytes only—no object paths, pick ids or user ids.
- `DELETE v1-me` collects the account's pick photo paths plus its UUID folder before `delete_user_account`, then
  removes them in batches after the database deletion succeeds. Storage failure does not change the successful
  account-deletion response; the nightly orphan pass is the fallback.
- Verification: focused Deno tests 43/43; full Deno suite 606/606; full Edge Function/test type-check passed.
  Mutation check confirmed that removing the final live-reference recheck makes the race regression test fail.
  SQL regressions cover safe defaults, service-only access, aggregate columns and a non-deleting cron. The first CI
  run correctly caught an implicit Supabase UPDATE grant on the config table; `bc5d647` explicitly revokes it and
  grants the runtime only SELECT. Re-run: fresh database, all SQL/RLS tests and rating-ledger concurrency passed;
  Integration against real migrated v1 handlers passed. Local database execution remained blocked only by the
  workspace Docker disk limit.
- After merge: keep `dry_run` for one week and review the per-kind counters. Only the owner decides whether to enable
  `delete`; this branch neither deploys nor changes the production mode (BLK-017).

## 2026-12-02 — photos of «Популярні», batch 1 (Claude)
- Owner sent generated photos (separate young and mature images, white background) for list items 1–10 of
  `docs/assets/species_photo_prompts.md`: hydnum_rufescens, hydnum_umbilicatum, albatrellus_confluens, albatrellus_ovinus,
  boletus_pinophilus, boletus_reticulatus, pleurotus_dryinus, pleurotus_pulmonarius, macrolepiota_procera,
  macrolepiota_mastoidea. Young/mature assigned by the pictures (no numbers in the message) — shown to the owner.
- Cut out with `scripts/species_photos/cutout.py` (#solid): mature → `assets/species/large/<id>.webp` 512×512,
  young → `small/<id>.webp` 192×192; added as `_popular` to kSpeciesLargePhotos/SmallPhotos. Also `pair.py` for
  future single «young + mature» images. Test now: Top-20 + poisonous all present, extras only from «Популярні»,
  small = large, every file exists. flutter analyze clean; catalog tests 17 passed. Branch claude/species-photos.
- Batch 2 (same branch / PR #205): list items 11–20 — tricholoma_equestre, clavulina_coralloides, cantharellus_friesii,
  cantharellus_amethysteus, craterellus_lutescens, craterellus_cinereus, craterellus_tubaeformis, suillus_placidus,
  suillus_variegatus, suillus_granulatus (file numbers follow the list order). Clavulina cut with pocket removal (gaps
  between branches), the rest #solid. 20 of 54 done; 15а (very young craterellus_lutescens → small only) still to come.
- Batch 3: items 21–29 — suillus_grevillei, xerocomellus_chrysenteron, amanita_excelsa, amanita_rubescens, amanita_crocea,
  kuehneromyces_mutabilis, armillaria_ostoyae, amanita_fulva, amanita_vaginata. Two versions of amanita_fulva were sent —
  used the later one (upturned edge and umbo, as the owner corrected). 29 of 54 done.
- Batch 4: items 30–39 — leccinellum_pseudoscabrum, leccinum_versipelle, leccinum_variicolor, leccinum_duriusculum,
  russula_delica, leccinum_albostipitatum, ramaria_botrytis (pocket removal), lactarius_deterrimus, lactarius_salmonicolor,
  tricholoma_terreum. 39 of 54 done.
- Batch 5: items 40–49 — lepista_personata, calocybe_gambosa, tricholoma_portentosum, lepista_nuda, russula_xerampelina,
  russula_virescens, russula_cyanoxantha, russula_foetens, lactarius_vellereus, polyporus_squamosus. 49 of 54 done.
- Batch 6: items 50–54 — laetiporus_sulphureus, lactarius_quietus, lactarius_piperatus, lactarius_subdulcis,
  lactifluus_volemus. All 54 «Популярні» now have young + mature photos (checked against the catalogue: none missing,
  none extra). Only 15а (a very young craterellus_lutescens for small) is still optional.

## 2026-12-02 16:35 UTC — scheduled run: B6.1 export, part 2 (Claude)
- No red CI in agent PRs (#202, #205 merged; #204 is Codex's). Task from BACKLOG (B9.x line): the support data export
  `export_user_data` missed everything added after 26.11. Migration `20261203120000_export_user_data_spores.sql`
  (format_version 2) adds: forecast views of own areas (with the area centre — found while checking), knowledge tests
  (results, attempts, question reports), point shares (by me / with me, by nickname), referrals (my code, invited by,
  invited — by nickname), spores (balance, ledger, chain claims) and bought shop items. The invitee's id (ref of a
  referral claim / ledger entry) is never exported.
- Test `export_user_data.sql` extended (tests 15–23, incl. «invitee id never appears in the export»). Local SQL tests
  33/33 files. Branch claude/b6-1-export-spores.

## 2026-12-03 12:30 UTC — QA: Flutter test started failing on main (Claude)
- `offline_test.dart` «Кордон області: без інтернету — збережена копія» fails on clean main since 2026-12-03 ~12:00 UTC.
  Cause: RegionsRepository saved the cache with the real clock (`LocalStore.write` default `DateTime.now()`) but
  checked staleness with the injected clock; the test's «+30 days from 10.11» = 10.12 is now < 7 days (refreshAfter)
  after the real save time. Fix: `savedAt: _now()`. Flutter tests 469 passed. Branch claude/fix-geometry-clock.
- Also (same PR): main has two migrations with version 20261203120000 — mine (#206, export) and Codex's (#204, photo
  cleanup stage 2); each PR was green alone, together `supabase db push` fails (schema_migrations_pkey). Deploy of
  fdfd0fd was skipped by the failing tests, so production has only #206's 20261203120000; Codex's migration was never
  applied anywhere → renamed to 20261203121000 (content unchanged). Local SQL tests: 88 migrations, 34/34 files. CI
  guard «Migration versions are unique» added to test.yml.

## 2026-12-03 — B9.6d: shop art — cabinets and profile backgrounds (Claude)
- Owner decision: birch cabinet is the free default trophy showcase for everyone; pine, dark oak and stone cabinets and
  all 8 profile backgrounds are sold for spores; free backgrounds stay the current level-based ones.
- Cabinets come from ready pictures (`scripts/shop/cut_cabinet.py` → frame/bay/wall/thumb webp); the frame is drawn in
  nine parts, a bay repeats per shelf; three shelves in the profile (finds & collections / hikes & friends / knowledge &
  seasons); night lighting ready for the future dark theme (UI-007). Medals got one semantic label each.
- Server: migration `20261203130000_shop_art_launch.sql` (removes unowned shelf_birch from sale, adds shelf_oak «Темний
  дуб» 60, enables pine/oak/stone + 8 bg_*); `loadEquipped` in shop.ts; `v1-me` returns `equipped` (guest — none,
  no query), friend profile returns its `profile_bg`/`trophy_shelf`; trophies carry `group`.
- App: profile hero uses the equipped background, cabinet = equipped shelf or birch; friend profile the same; shop goods
  show artwork; after buy/equip the profile refreshes.
- Checks: local SQL tests 35/35 files; deno 609 passed; flutter analyze clean; flutter test 471 passed, 1 failed —
  offline_test (clock bug on main, fixed by PR #208). Branch claude/shelf-textures.

## 2026-12-04 00:34 UTC — scheduled run: red CI in #209–#211 (Claude)
- Runbook step 4: our PRs #209, #210, #211 were red only because they inherit main's two known problems. Merged
  #208's branch (`claude/fix-geometry-clock`) into each of them, so they are green on their own and merge cleanly
  whichever order the owner chooses (#208's diff disappears from them once #208 is merged).
- Checks on claude/shelf-textures after the merge: no duplicate migration versions; local DB 89 migrations, SQL tests
  35/35 files; flutter analyze clean; flutter test 472 passed (offline_test fixed). Corrected the earlier SQL count
  (it is 35 test files, not 36 — the counter included the «migrations applied» line).
- No new PR this run (runbook: not while ours are red).

## 2026-12-06 — B9.6d: pick markers from the owner's art, added to PR #209 (Claude)
- Owner sent 5 marker pictures and asked to add them to #209. Cut the white background out (flood fill from the edges,
  inner white circle kept), saved WebP with transparency: `assets/shop/pick_marker/<id>.webp` 128×128 for the map and
  `<id>_thumb.webp` 256×256 for the shop.
- Server: migration `20261206100000_pick_markers.sql` enables the 5 `marker_*` items; `get_picks_map` returns
  `marker_item` — the AUTHOR's equipped marker, only on a private point seen by the author or by a friend it was shared
  with (B9.4); public and other people's points stay standard (status colour); a disabled item is not shown.
  `v1-picks/map` passes it through (`mapMarkerItem`, only `marker_*` ids). OpenAPI: `MapPick.marker_item`.
- App: the map draws the marker picture (decoded by Flutter, sent to MapLibre as PNG of the same size as the mushroom,
  tip at the bottom) with the same lock / gift badge; unknown id → standard mushroom. Shop shows the pin itself on the
  shelf; after buy/equip the map points reload.
- Checks: local DB 90 migrations, SQL tests 36/36 files (new `pick_markers.sql`); deno 610 passed; flutter analyze
  clean; flutter test 476 passed (new `pick_marker_shop_test.dart`); gallery shots 34_shop_art, 35_map_markers.

## 2026-12-02 20:35 UTC — scheduled run: B9.6d shop art prompts (Claude)
- No red CI in agent PRs (#206 green, waiting for the owner). Next ready BACKLOG item: B9.6d prompts. File
  `docs/assets/shop_item_prompts.md`: 19 prompts — 8 profile backgrounds (3:2, calm centre for the avatar at ~36 %
  height, darker bottom third for the text), 3 shelves as 2 seamless textures each (dark back wall for medals, lighter
  plank — like oak_dark/oak_plank today), 5 map markers (one teardrop form, readable at 32 pt, white background to cut
  out), 3 share-card frames (decoration only at the edges, empty parchment centre). Each item: target file and size.
- Rating points onto chains not started — product rule change; recorded as BLK-018 for the owner.

## 2026-12-03 00:35 UTC — scheduled run: no ready task; BACKLOG statuses reconciled (Claude)
- Agent PRs #206, #207 green, waiting for the owner. No BACKLOG item is ready without the owner: album/gifts (B9.6e/f —
  open questions), shop art and styles (B9.6d/c — images), rating chains (BLK-018), quiz modules 3–7 and B8 trips (on
  the owner's request), B3.0b stage 2 is Codex's (#204 open).
- Reconciled stale statuses with GitHub (in PR #207 to avoid a second docs PR): UI-006 #192 merged, B6.1 follow-up #164
  merged and part 2 in #206, B9.6c #202 merged, rating chains → BLK-018.

## 2026-12-03 04:35 UTC — scheduled run: nothing ready (Claude)
- #206 merged; #207 green. Owner sent shelf textures (birch, pine) at 04:30: showcase built from them on branch
  claude/shelf-textures (ShelfStyle — oak stays default; screenshots 24–26 sent), waiting for the owner's choice
  (glass glare, thicker shelf, side posts, darker birch frame, default wood) before a PR. No other BACKLOG item is
  ready without the owner (see 00:35 run).

## 2026-12-03 16:35 UTC — scheduled run: DOC-002 DB schema docs (Claude)
- Red CI in agent PRs: #209 fails only on main's two known problems (duplicate migration version 20261203120000 →
  `schema_migrations_pkey`, and offline_test clock) — both fixed by #208 (green, waiting for the owner). #207 green.
- No ready product task in BACKLOG (the rest waits for owner art or decisions), so took a docs gap: docs/DB_SCHEMA.md
  missed 17 tables and 8 `users` columns added since 2026-11-25. Generated a new section from a fresh local DB
  (88 migrations) with `scripts/dev/local-db/describe_tables.py` (groups added), overview now 61 tables, users
  columns described from their migrations. All 17 new tables have RLS on. Branch claude/doc-002-db-schema.

## 2026-12-03 20:34 UTC — scheduled run: DOC-003 API.md endpoint table (Claude)
- Red CI in agent PRs: #209 and #210 fail only on main's known problems (duplicate migration version, offline_test
  clock), fixed by #208 (green, waiting for the owner). #207, #208 green. Main unchanged since the last run.
- No ready product task, so another docs gap: the v1 table in docs/API.md missed 18 endpoint rows added since
  2026-11-25 (friends, invite, quiz, shop, guardian, spores, trophies, pick shares/edit, analysis feedback/push/areas).
  Rows written from openapi/v1.yaml and checked against the handlers for guest/handle rules (friends: account with
  a handle; shop: guests may look, buying needs an account; quiz: guests train without points). Only things already
  on main are described (trophy `group` and friend's equipped items come with #209). Branch claude/doc-003-api-table.

## 2026-12-04 04:34 UTC — scheduled run: UI-001e stress tests for the shop & co (Claude)
- Open agent PRs #207–#211 all green (after last run's merge of #208 into #209–#211); no review comments.
- No ready product task, so extended UI-001 to the screens added after part 4: `test/a11y/economy_stress_test.dart`
  — Магазин (three shelves with art, long names/statuses), Спори, Запрошення, Навчання, Точки від друзів × small
  phone 320×568, 360×640 text ×2, landscape 640×360 text ×1.3; plus a check that all three shop shelves render.
- Found and fixed: the shop purse row overflowed by 81 px at text ×2 — «Як заробити» is now Flexible and wraps
  (`shop_screen.dart`). The test fails without the fix (2 failures) and passes with it.
- Checks: flutter analyze clean; flutter test 488 passed. Branch claude/ui-001e-economy-stress, based on #209
  (the shop with art), so the PR also shows #209/#208 until they are merged.

## 2026-12-04 08:34 UTC — scheduled run: UI-001f, rest of the screens into #212 (Claude)
- Open agent PRs #207–#212 green; main unchanged; no comments. To avoid one more PR (6 open), extended #212 in the
  same area instead of opening a new one.
- Added to `test/a11y/economy_stress_test.dart`: quiz in progress (QuizScreen), «Ім'я й нік» with a locked handle,
  the hike I guard with SOS (WatchedHikeScreen), plus a check that these three render content (first question,
  lock date, coordinates for 112), so the stress test cannot pass on an empty/error state. No overflows found.
- With this, every Flutter screen has a stress test except the map and the camera (platform views).
- Checks: flutter analyze clean; flutter test 498 passed. Branch claude/ui-001e-economy-stress (PR #212).

## 2026-12-04 12:34 UTC — scheduled run: time-bomb audit (Claude)
- Open agent PRs #207–#212 green; main unchanged; no comments.
- Audit for tests that break on a date (like the offline_test bomb fixed in #208): Deno suite under libfaketime at
  2026-12-22, 2027-01-15 and 2027-06-15 → 609 passed each (real clock: 609). Flutter cannot run under faketime
  (flutter_tester hangs — tried a wrapper only around flutter_tester, restored afterwards), so its 14 files with
  `DateTime.now()` were reviewed by hand together with their tests (catalog season, quiz retry time, weather hazards,
  analysis auto-refresh, «now» hour): no time bombs found.
- Suggested QA-004 for Codex (CI zone): shifted-clock Deno runs as a non-blocking CI step. No code change this run;
  recorded on the #212 branch to avoid a new PR.

## 2026-12-04 16:34 UTC — scheduled run: #208 merged; wave alerts job found failing (Claude)
- Owner merged #208 (c92f467): main green, «Deploy to Supabase» succeeded (deployed Codex's B3.0b stage 2 —
  default mode stays `dry_run` per BLK-017). Merged main into the #212 branch (clean). Open agent PRs #207, #209–#212
  green; no comments.
- Found: the scheduled «Wave alerts» workflow fails every day (2026-11-26 … 2026-12-04); after OPS-001c the error is
  `v1-wave-alerts returned HTTP 401 (unauthorized)` — the function does not accept the key the runner sends. Codex
  zone and needs a production key check, so recorded as BLK-019 / OPS-003 with the evidence and the likely cause
  instead of guessing a fix. My shop commits only touched rate limits in `http.ts` (checked) — unrelated.

## 2026-12-04 20:34 UTC — scheduled run: #207 conflict with main resolved (Claude)
- All open agent PRs green; main unchanged since #208; no comments. Test-merged every PR branch with main: #207
  conflicted (BACKLOG/PROGRESS after #208) → merged main into `claude/b9-6d-shop-prompts`, kept #207's newer BACKLOG
  lines, PROGRESS from both sides. #209, #210, #211, #212 merge cleanly. Wave alerts still failing (BLK-019, Codex).

## 2026-12-06 08:34 UTC — scheduled run: conflicts in #210–#212 after #209 merged (Claude)
- Owner merged #209 (main a8b8fef, CI green, deploy green). #210, #211, #212 became unmergeable — the only conflict was
  `docs/agent/PROGRESS.md` (both sides kept). Merged main into each branch, no force push.
- Checks on claude/ui-001e-economy-stress after the merge: flutter analyze clean, flutter test 502 passed. #210/#211
  change docs only.
- No new PR this run. Open agent PRs: #207, #210, #211, #212 (all green before this run).

## 2026-12-06 — conflicts again after #207 merged; agent records moved into #212 (Claude)
- Owner merged #207 (ba2db97). #210, #211, #212 conflicted again: every agent PR appends to the end of
  `PROGRESS.md` (and #210/#211 insert DOC-002/DOC-003 at the same place in `BACKLOG.md`), so each merge breaks the
  others. Merged main into all three (both sides kept, no force push).
- To stop the chain: #210 and #211 now change only their docs (`DB_SCHEMA.md` + `describe_tables.py`, `API.md`);
  their BACKLOG/PROGRESS records moved into #212. From now on agent records go into one PR at a time.

## 2026-12-06 12:34 UTC — scheduled run: DOC-004 records reconciled after #207–#214 (Claude)
- Since the last run the owner merged #207, #210, #211, #212 (all agent PRs) and Codex's #213 (OPS-003 wave-alert key
  fallback) and #214 (OPS-004). Main 475c295 green, «Supabase Preview» completes again (the stuck run on a8b8fef
  finished `success` at 10:45 UTC). Open agent PRs: none.
- No ready product task for Claude (remaining items wait for owner art — share cards, album — or owner decisions:
  BLK-018, B8, B3.10 modules 3–7 on request). Took a records/doc gap instead (DOC-004): BACKLOG statuses (UI-001e/f,
  DOC-002/003, B9.6d, UI-007 prerequisite, OPS-003), BLOCKERS (BLK-019 fix merged — waits for the next scheduled run;
  BLK-020 resolved), API.md (map point `shared_from_label` / `marker_item`, `v1-me` `equipped`).
- Checks: docs only, no code. Branch claude/doc-004-reconcile-dec06.

## 2026-12-06 — owner requests: cabinet on Android, region in the Map tab; #215 conflict (Claude)
- #216 (merged, d63dc03): trophy cabinet frame on Android/Impeller — `centerSlice` was passed in image pixels instead
  of logical units, so shelves spilled past the frame; medals now fill the shelf (56…76 px, whole ones only, clipped
  to the inner edge); long single-word titles shrink instead of breaking. Shop: images decoded at display size, blur
  shadow under the shelf replaced by a gradient, cabinet in a RepaintBoundary (not measured on a device — BLK-010).
- #217 (merged, 16fcebc): region chosen in the Map tab (ADR-016 §16.4, PO 2026-12-06). `v1-me` no longer sends
  `select_region`; onboarding = terms (+ profile for accounts). Map without a region shows a picker («лише одна
  область», «дві — у Pro», one free correction within 24 h, confirm), then the usual offline-map download with
  «Змінити». Open owner question: Pro «дві області» vs ADR-016 «змінити один раз» (UI copy only so far).
- #215 conflicted with main in `docs/API.md` (same `v1-me` row): kept #217's onboarding text and #215's `equipped`.

## 2026-12-06 — owner requests: shelves for other users, +10 spores for downloads; #218 conflict (Claude)
- #218 (merged, 4af6933): +10 spores once each for the offline map, catalog photos and the AI model download
  (ADR-021 §21.6.2). Migration `20261206120000_download_spores.sql` (kind `download`, table `download_events`,
  `record_download` for service_role, guest events awarded by cron after sign-in), `v1-me` PATCH `downloaded`, SnackBar
  in the app. Another user's profile shows a shelf only when at least one trophy on it is earned (earned only).
- #218 conflicted with main after #215/#217; merged main in (both sides kept). One CI job hit a runner port conflict —
  re-ran, green.

## 2026-12-06 16:34 UTC — scheduled run: wave alerts still 401 after #213 (Claude)
- Main 4af6933 green, deploy success. Open agent PRs: none. No ready Claude product task in BACKLOG.
- «Wave alerts» scheduled run 2026-12-06 14:26 UTC (27625b5, includes Codex #213) failed again with
  `HTTP 401 (unauthorized)`. No legacy-retry line in the log → the runner had only one key, and the function
  rejected it. #213 cannot help; it needs owner key configuration. Recorded in BLOCKERS BLK-019 and BACKLOG OPS-003.
- Checks: docs only, no code. Branch claude/blk-019-still-401-dec06.

## 2026-12-06 — owner request: region change before the offline map is downloaded (Claude)
- Owner screenshot: the Map tab showed «Офлайн карта · Житомирська · Зміна області доступна один раз у Pro або через
  підтримку» and no region choice — the account had picked its region in the old onboarding more than 24 h ago.
- Owner decision (asked in chat): until the offline map has been downloaded once, the region can be changed freely,
  old accounts included; ADR-016 limits apply after the first download. #220: `v1-me` reads `download_events`
  (`basemap`), logs `source = before_map`, fail closed on read error; migration `20261206140000`; picker copy;
  ADR-016 §16.4.5. Checks run locally: Deno 622 passed, SQL 39 ✓, Flutter analyze clean + 520 passed; CI green.

## 2026-12-06 20:34 UTC — scheduled run: nothing new to take (Claude)
- Main 78a6d49 green (#219 merged). Open agent PRs: #220 (green, mergeable). No ready Claude task in BACKLOG
  (remaining items wait for owner art or decisions; QA-004 is Codex's). BLK-019 (wave alerts 401) still waits for
  the owner's key configuration. Records for this run added to #220 (one PR holds agent records at a time).

## 2026-12-07 — OPS-003d: Wave alerts authentication through GitHub OIDC (Codex)
- Rechecked the first post-#213 scheduled run #47660836638: it failed with the handler's `401 unauthorized` and
  printed no legacy retry, proving that the Management API exposed only one unusable invocation candidate.
- PR #221 replaces that hosted-job credential lookup with a short-lived GitHub Actions OIDC token. The function
  verifies GitHub JWKS and exact repository, workflow, branch, event, runner, SHA and audience claims; the existing
  server-key path remains for internal callers. The workflow no longer exposes `SUPABASE_ACCESS_TOKEN` to invoke.
- Commit `faef8bb`; branch `codex/ops-003d-wave-alert-oidc`. No production workflow was dispatched and no secret was
  read or changed. Local checks: Node 43/43, Deno 627/627, full Deno type check, dependency audit and workflow policy
  all pass. Completion waits for green PR CI, merge and one successful live run approved or observed by the owner.

## 2026-12-07 — owner clarification: no forecast before the offline map (Claude)
- Owner clarification: no forecast before the offline map is downloaded (weather request limits); the
  Forecast tab shows only the analysis of an area chosen on the downloaded map. Checked the client: that is already
  so — `/v1-analysis` is called only for areas, areas are created only on the downloaded map, the old point forecast
  (`ForecastView`, `/v1-forecast`) is not used by any screen. ADR-016 §16.4.5 wording corrected in #222
  (follow-up: the commit reached the #220 branch after #220 was merged).

## 2026-12-07 — QA-004: shifted-clock Deno diagnostics in CI (Codex)
- Branch / SHA: `codex/qa-004-shifted-clock-deno` @ `e06d4ee`; PR #224 into `main`, no auto-merge.
- Added a non-blocking unit-job diagnostic that installs Ubuntu `faketime` and runs the complete Deno suite at
  `+18d`, `+42d` and `+193d`. Each offset runs even if an earlier one fails; Flutter remains outside faketime.
- Regression-first workflow guard failed before the step existed, then passed with mutation cases for blocking
  mode, a missing offset and early termination. Local checks: policy 21/21, all Node CI tests 47/47, ordinary Deno
  627/627, each of the three shifted runs 627/627, full Deno type check, YAML parse and `git diff --check` pass.
- PR CI: both push and pull-request unit jobs ran the hosted `faketime` step successfully; the log confirms
  627/627 separately at `+18d`, `+42d` and `+193d`. All blocking PR checks are green.
- OPS-003 follow-up: #221/#223 merged; no post-merge Wave alerts run exists yet, so BLK-019 remains open without a
  production dispatch from the agent.

## 2026-12-07 — owner request: only the region on the map, stable backdrop (Claude)
- Owner: the map lags, and when zoomed in the neighbouring region's map shows through the pale mask. Agreed scope
  (asked in chat): clip the offline map to the region border + keep the backdrop texture but make it one stable
  layer at every zoom.
- `scripts/basemap/clip_to_region.py` (+ requirements, 5 unit tests, CI step): tiles inside kept byte for byte,
  outside dropped, border tiles clipped per feature; points outside removed. Workflow «Basemap» runs it after
  tile-join. Tried on the published Zhytomyr file with the seed border: 27 240 → 17 333 tiles (9 907 dropped,
  1 670 clipped), 44.5 → 41.0 MB, 14 s; before/after renders at z9/z12 show nothing left outside the border.
- Client: backdrop fill layer without `maxzoom` 9.5. Flutter analyze clean, 520 tests passed. Frame times on a
  device not measured (BLK-010). Needs the owner to run «Basemap» (`all`) after merge.

## 2026-12-07 08:34 UTC — scheduled run: monthly «Basemap» failed for all regions; single download (Claude)
- Since the last run the owner merged #220, #222, #226 and Codex's #221/#223–#225. Main 4cef301 green.
- Found: the scheduled «Basemap» run of 2026-12-04 (cron 3rd of the month) failed in all 27 region jobs:
  `curl: (7) Failed to connect to download.geofabrik.de` — every job downloaded the ~1 GB Ukraine extract itself,
  the cache was empty (new week key), and `--retry` does not retry connection failures. Nothing was published; the
  November files stay in the release.
- Fix (branch claude/basemap-single-download): a separate `Ukraine extract` job downloads once (retries on all
  errors, md5 check) into the weekly cache; region jobs only restore it (`fail-on-cache-miss`). Workflow policy
  check valid (21 tests pass). Not run here: the workflow itself (it publishes data); the next run is the owner's
  manual `all` for #226 or the cron on 2027-01-03.

## 2026-12-07 — post-merge operations/state check (Codex)
- #224 (QA-004) and its state PR #225 are merged; BACKLOG now marks QA-004 done. Claude PRs #226/#227 also merged;
  no open agent PR remains at this check. Their map/basemap area was not modified by Codex.
- OPS-003 remains live-confirmation only: GitHub has no Wave alerts run after #221 was deployed. No production
  workflow was dispatched from the agent session.
- B3.0b stage 2 is deployed in `dry_run` since successful deploy run #47336638378 ended 2026-12-04 12:46 UTC.
  Static review found a coherent cron auth chain: Vault legacy service-role key → `x-mr-server-key` → handler
  allowlist containing legacy and new server keys. Current Supabase connector access lists other projects only, so
  aggregate `photo_cleanup_runs` monitoring is unavailable; earliest full-week owner review is 2026-12-11 12:46 UTC.
- Documentation-only state reconciliation; `git diff --check` passed. No code, secret, database or production mode
  was changed.

## 2026-12-07 16:34 UTC — scheduled run: no ready task; Basemap re-run explained; state only (Claude)
- No open agent PR, main 29d55da green. No `ready` item in Claude's zone: the rest are done, postponed (B3.12),
  waiting for the owner (B3.10 modules 3–7, B9.6d art, B8 scope, UI-007, B9.x/BLK-018) or need a device (BLK-010).
- «Basemap» #7: the owner's «Re-run all jobs» (attempt 2, 07:18–07:37 UTC) failed again in all 27 jobs. A re-run
  uses the workflow of the original commit (`fdfd0fd`, 2026-12-04), so none of the fixes reached it: 22 jobs failed at
  Planetiler (`latest` jar now requires Java 25, the old workflow sets up 21), 5 at the Geofabrik download. Main already
  has the fixes — Java 25 + pinned Planetiler with sha256 (OPS-004 `abbc80f`), single download (#227), clip (#226).
  Told the owner: start a new «Run workflow» on `main` with `all` and publish on, not «Re-run». The release still holds
  the November files.
- Wave alerts: no run after #221 yet — today's cron did not fire (BLK-019 update). Not dispatched by the agent.
- Map lag (owner report): static review of `map_screen.dart` found no new hotspot — overlays are pushed after the frame
  and only when changed, the forest index is built in an isolate, the camera constraint updates only on camera idle.
  The remaining cause is native rendering of the unclipped file (fixed by #226 once the owner rebuilds) and needs a
  device measurement (BLK-010). Documentation only; no code, workflow, secret or production change.

## 2026-12-07 20:34 UTC — scheduled run: wave alerts work again (Claude)
- Only open agent PR is this state PR #229 (green, clean). Main 29d55da unchanged; no new «Basemap» run yet (the owner's
  manual `all` is still pending, release holds the November files).
- «Wave alerts»: the scheduled run arrived late (created 17:00 UTC instead of 05:15) and **succeeded** with the #221
  OIDC auth — `{"users":0,"areas":0,"sent":0,"skipped":0}` (nobody eligible yet). BLK-019 resolved, OPS-003 done.
- No ready Claude task; state only, appended to #229 (one state PR at a time).

## 2026-12-08 08:34 UTC — scheduled run: owner's Basemap #8 fails on a Planetiler env clash; fix PR #230 (Claude)
- The owner started «Basemap» #8 manually (`all`, 08:30 UTC, main 29d55da). Ukraine extract and region list passed;
  every region job then failed at Planetiler: `ERROR --version: expected true or false, got "v0.11.1"`. Planetiler reads
  `PLANETILER_*` environment variables as options, so the workflow env `PLANETILER_VERSION` (OPS-004) became `--version`.
  Nothing published (publish is a later step of the failed job).
- Fix PR #230 (branch claude/basemap-planetiler-env, CI area taken because it blocks the owner's run in progress):
  `PT_JAR_VERSION` / `PT_JAR_SHA256`; the workflow policy guard rejects `PLANETILER_*` names in basemap.yml (+1 negative
  test, 22 pass); the guard rejects current main and accepts the fix. Next: owner merges #230 and starts a new
  «Run workflow» (`all`, publish on).

## 2026-12-09 16:02 UTC — Basemap rebuild published all clipped regions (Codex)
- Main `fb46763` includes Claude's #226/#227/#229/#230; the owner's new «Basemap» `all` run #48341488900 completed
  successfully (29/29 jobs: setup plus all 27 region jobs). This is a new workflow dispatch on current main, not a
  re-run of the obsolete December 4 workflow revision.
- Release `basemap-data` contains exactly 27 `.pmtiles` and 27 matching `.json` assets. All 54 assets were updated on
  2026-12-09; total PMTiles size is 1,107,856,144 bytes. The prior November files are no longer present.
- This confirms the Planetiler variable fix (#230), one-time extract path (#227) and region clipping pipeline (#226)
  in the hosted workflow. The owner still needs to use «Оновити офлайн карту» in the app and verify appearance/frame
  timing on a physical device (BLK-010).
- Observation and documentation only: Codex did not dispatch the production workflow, change release assets, modify
  code/configuration or enable B3.0b deletion. B3.0b remains `dry_run` until the full-week review after
  2026-12-11 12:46 UTC.

## 2026-12-10 09:50 UTC — CI-003b artifact actions moved to validated Node 24 majors (Codex PR #232)
- B3.0b remains intentionally paused in `dry_run` until the full-week review after 2026-12-11 12:46 UTC. With no
  other unblocked Codex plan item, continued CI-003's already validated artifact upgrade from fresh `main` rather
  than merging the stale Dependabot #22/#23 heads.
- Replaced every remaining workflow `actions/upload-artifact@v4` with v7 and `download-artifact@v4` with v8 across
  Android, Basemap, forests, forest type, trails and season replay. Existing names, paths, retention and publication
  conditions are unchanged; no workflow was dispatched.
- Added a repository policy guard and mutation tests that reject any artifact action major other than upload v7 /
  download v8. Regression-first run failed on the first legacy reference as expected; after the changes the focused
  policy suite passes 25/25 and all Node CI tests pass 51/51. `actionlint` is not installed locally; hosted PR checks
  provide the actual Actions validation.
- Claude-owned Flutter/product work was not touched. Next Codex checkpoint remains B3.0b aggregate review; root npm
  production dependency refresh is the next independent maintenance candidate if that review is still unavailable.

## 2026-12-10 — one stable backdrop layer (owner request; Claude)
- Owner after the 2026-12-09 rebuild (#230, run #48341488900): the map is faster and steadier; the backdrop still vanished
  on zoom and looked like 3–4 changing layers. Cause: `fill-pattern` is screen-space and cross-fades at every integer zoom.
- Branch claude/map-backdrop-single-layer: the same art composed once into a ground-anchored canvas (image source + raster
  layer under a light region «ground» fill and under the map data); sage fill stays as fallback. Zhytomyr on a 412×870
  phone: 1045×653 px canvas, 390 KB PNG, repeat = 512 logical px at the start view (unchanged look).
- Checks: `flutter analyze` clean; `flutter test` 525 passed (4 new backdrop tests, 1 new style-order test). Not measured:
  frames on a physical device (BLK-010); the native image source is not exercised by unit tests. Needs a new APK.

## 2026-12-10 — region change without the map on this phone (owner request; Claude)
- Owner after reinstall: the Map tab showed «Зміна області доступна один раз у Pro або через підтримку» although
  no offline map was on the phone. Cause: `hasDownloadedMap` reads account-level `download_events`.
- PO chose «немає карти на телефоні — раз на 30 днів». Branch claude/region-change-no-local-map: client sends
  `map_on_device` (any non-empty `basemap-*.pmtiles`; nothing sent if the check fails); v1-me allows a
  `no_local_map` change once per 30 days, otherwise names the next date; migration 20261210120000 (source CHECK).
- Checks: Deno 632 passed; `deno check` v1-me + tests OK; local DB 40 SQL tests ✓ (new region_change_no_local_map.sql);
  OpenAPI model check OK; `flutter analyze` clean; `flutter test` 527 passed. Not run: a real device flow.

## 2026-12-10 — CI-004a checkout moved to Node 24 (Codex PR #236)
- Baseline: `main` `82dcbac` includes merged Codex PR #234 and Claude PRs #233/#235; no open `codex/*` or
  `claude/*` PR remained. Security, integration, tests and deploy checks on that SHA were green; Android was still
  running at the start of this task. B3.0b remains in `dry_run` until the full-week review after 2026-12-11 12:46 UTC.
- The stale Dependabot PR #3 covered only 23 older checkout sites. Fresh branch
  `codex/ci-004a-checkout-node24` updates all current 25 references in 17 workflows from
  `actions/checkout@v4` to `@v7`, including the newer integration and migration jobs.
- Upstream verification: signed v7 commit `3d3c42e`; `action.yml` declares `node24`; `fetch-depth` and all defaults
  used here remain available. The repository has no `pull_request_target` or `workflow_run`, so v7 fork hardening
  does not change current triggers. Workflow commands, permissions, secrets and publication conditions are unchanged.
- Regression-first repository check failed as expected on the first legacy reference (26/27). After the update:
  focused policy tests 27/27, all Node CI tests 58/58, repository workflow check passed, 18/18 YAML files parsed,
  25/25 checkout references are v7 and `git diff --check` passed. `actionlint` is not installed; hosted PR checks
  remain authoritative. Commit `58dcd9d`; PR #236; no workflow dispatch, deploy or auto-merge.
- Agent-state reconciliation: CI-003b is marked merged (#232) and DEP-001 is recorded as merged (#234). Claude-owned
  Flutter/map work remains separate and was not modified.

## 2026-12-10 — CI-004b cache actions moved to Node 24 (Codex PR #239)
- Baseline: CI-004a PR #236 merged as `7654a86`; Claude state/map PRs #237/#238 then merged, and current `main`
  `f122648` passed Tests, Security, integration and Android. No open `codex/*` or `claude/*` PR remained when work
  started. B3.0b still waits for the full-week review after 2026-12-11 12:46 UTC.
- Branch `codex/ci-004b-cache-node24` updates six production references across Basemap, forest type, forests and
  trails from cache v4 to v5 without changing cache keys, paths or data workflow behavior. Upstream signed commit
  `caa2961` declares Node 24 and preserves every used input/output. Its runner minimum is 2.327.1; this repository
  uses only GitHub-hosted runners.
- `test.yml` now has a same-repository PR smoke chain: the main cache action schedules a unique payload save in its
  post-step, a dependent job restores the exact key through restore-only v5, and verifies the payload. One bounded
  retry covers service consistency; fork PRs skip this write-dependent smoke instead of failing on read-only access.
- Regression-first policy run rejected three legacy Basemap references as expected (29/30). After the update:
  focused policy 30/30, all Node CI tests 61/61, repository workflow check passed, 18/18 YAML files parsed, all nine
  cache-family references are v5, no self-hosted runners were found and `git diff --check` passed. Commit `c983259`;
  PR #239. Hosted save and restore jobs passed in 6 s and 4 s respectively; the current PR head completed with
  19 successful checks, 8 expected skips and no failures. No production workflow dispatch, deploy or auto-merge.
- Claude-owned Flutter/map files from #238 were not modified.

## 2026-12-10 — CI-004c setup-python moved to Node 24 (Codex PR #241)
- Baseline: CI-004b PR #239 merged as `d98a607`; Claude map PR #240 then merged. Current `main` `20d26ed` had green
  Security and integration while its Tests/Android runs were still active; the preceding #239 merge SHA was fully
  green. No open `codex/*` or `claude/*` PR remained. B3.0b still waits for the full-week review after
  2026-12-11 12:46 UTC.
- Branch `codex/ci-004c-setup-python-node24` updates all eight references in seven workflows from v5 to v6 while
  preserving Python 3.12, command order and package installation behavior. Signed upstream commit `ece7cb0` declares
  Node 24; its only documented breaking change is runner >=2.327.1, and this repository has no self-hosted runners.
- Regression-first repository policy rejected the first legacy reference as expected (31/32). After the update:
  focused policy 32/32, all Node CI tests 63/63, repository workflow check passed, 18/18 YAML files parsed, all eight
  setup-python references are v6, no self-hosted runners were found and `git diff --check` passed. Commit `0d74ba3`;
  PR #241. Hosted Forest type validation and both unit runs passed with v6; the current PR head completed with
  18 successful checks, 7 expected skips and no failures. No production workflow dispatch, deploy or auto-merge.
- Claude-owned Flutter/map files from #240 were not modified.

## 2026-12-10 — CI-004d active setup-node moved to Node 24 (Codex PR #243)
- Baseline: CI-004c PR #241 and Claude state PR #242 merged; current `main` `90bc02c` passed Tests, Security and
  integration. No open `codex/*` or `claude/*` PR remained. B3.0b still waits for the full-week review after
  2026-12-11 12:46 UTC.
- Branch `codex/ci-004d-setup-node-node24` updates only the blocking Tests workflow from setup-node v4 to v6,
  preserving Node 24 and explicit npm caching. Signed upstream commit `2499707` declares Node 24; runner >=2.327.1
  is compatible with the repository's GitHub-hosted runners. No workflow uses the removed `always-auth` input.
- `codex-autonomy.yml` remains on v4 and was not edited: the owner's manual-only instruction keeps autonomous AI
  automation outside agent changes. The policy guard rejects legacy setup-node everywhere else and has an explicit
  test for this owner-gated exception.
- Regression-first policy rejected active `test.yml` v4 as expected (34/35). After the update: focused policy 35/35,
  all Node CI tests 66/66, repository workflow check passed, 18/18 YAML files parsed, no self-hosted runner or
  `always-auth` input was found, and `git diff --check` passed. Commit `ac949f7`; PR #243; hosted dependency-security
  jobs passed with v6 (11 s and 25 s); the current PR head completed with 15 successful checks, 3 expected skips and
  no failures. No workflow dispatch, deploy or auto-merge.
- Claude-owned product/Flutter files were not modified.

## 2026-12-10 12:34 UTC — scheduled cycle (Claude)
- PR #235 (region change without the map on the phone) merged 11:22; «Deploy to Supabase» on 82dcbac succeeded; the
  test APK was rebuilt at 12:12 (main 7654a86). main CI green. No open agent PRs; 19 open dependabot PRs untouched.
- Owner asked for a sharper backdrop: BLK-021 (waiting for owner-generated art; reference + prompt delivered).
- No ready Claude-zone BACKLOG item; the rest waits for owner decisions (BLK-018, BLK-021) or device measurements (BLK-010).

## 2026-12-10 16:34 UTC — scheduled cycle (Claude)
- Owner requests this afternoon: backdrop as a sharp wallpaper behind a translucent map with tilt parallax (#238, merged
  14:15) and a «floating map» depth feel — baked blur + haze and a soft region shadow (#240, merged 16:25). Checks:
  `flutter analyze` clean, `flutter test` 537 passed, CI green on both. Test APK rebuilt 16:34 UTC.
- main CI green; no open agent PRs (Codex #241 open). No ready Claude-zone item; waiting for the owner's device check
  (smoothness, blur strength) and decisions (BLK-018) / measurements (BLK-010).

## 2026-12-11 — CI-004e setup-java moved to Node 24 (Codex PR #244)
- Baseline: CI-004d PR #243 merged as `81da66d`; no open `codex/*` or `claude/*` PR remained. B3.0b still waits for
  the full-week dry-run review after 2026-12-11 12:46 UTC, so the next independent CI-004 stage was selected.
- Branch `codex/ci-004e-setup-java-node24` updates Android test APK, manual store AAB and Basemap from setup-java
  v4/v5 to v6. Temurin JDK 21/25, Gradle cache paths and command order are unchanged. Because v6.3 makes compiler
  annotations opt-in, every site explicitly sets `problem-matcher: true` to preserve the prior diagnostic behavior.
- Upstream verification: floating v6 points to signed commit `d1374f8` and declares `node24`; existing Temurin and
  cache inputs are supported, removed legacy Adopt distributions are not used, and all jobs use hosted runners.
- Regression-first policy rejected `android-store.yml` v4 as expected (36/37). After the update: focused policy
  37/37, all Node CI tests 68/68, repository workflow check passed, 18/18 YAML files parsed, all three setup-java
  references are v6, no self-hosted runner was found and `git diff --check` passed. Root `npm test` is an existing
  empty placeholder and fails with `Error: no test specified`; it is not the CI test command. Commit `79f826e`;
  PR #244. Hosted Android completed the setup-java v6 step, APK build, artifact upload and cache post-step in 9m39s;
  the current head completed with 16 successful checks, 4 expected skips and no failures. Basemap is intentionally
  excluded from PR execution by its data-workflow safety guard. No workflow dispatch, deploy or auto-merge.
- Claude-owned Flutter/map files, B3.0b production mode and the owner-gated autonomy workflow were not modified.


## 2026-12-11 12:34 UTC — scheduled cycle (Claude)
- UI-009: own live elements for shop groups from the owner's art — lantern over «Поличка трофеїв» (candle flicker lights
  the boards, heavy slow swing on touch) and postcards on clothespins over «Листівки» (flutter, neighbours answer).
  Branch claude/shop-lantern-cards, stacked on #247 (contains #245, #246). `flutter analyze` clean, `flutter test`
  569 passed. Not measured on a device (BLK-010). The great tit waits for the owner's video clips (BLK-022).
- Owner cancelled the great tit; added a compass over «Значок моїх точок» instead (owner art). `flutter test` 572 passed.

## 2026-12-11 16:34 UTC — scheduled cycle (Claude)
- The owner merged #245–#248 (share-card frames, instant shop, live wall panels, lantern / compass / postcards). #246
  had a BACKLOG-only conflict after #245; resolved by keeping both entries, the same resolution merged into #247/#248.
- State: PERF-002, UI-008, UI-009 marked done. No open agent PRs; no ready BACKLOG task in Claude's zone (the rest waits
  for the owner — BLK-018 — or for device measurements — BLK-010).

## 2026-12-11 — review of Codex PR #249 (Claude, owner request)
- Scope clean (3 workflow lines, guard, tests, quality report); CI script tests 71/71 locally; upstream v3 README confirms
  exact old CLI versions are supported; first post-merge deploy passed. Two guard gaps found and handed to Codex as
  CI-004g (owner request): false pass when the next step starts with a key other than name/uses/run; quoted pin rejected.

## 2026-12-11 — owner request (Claude)
- UI-010: shop item card redesign from the approved mockup — framed photo on the left with a minimal idle animation,
  info on the right, description note, wallet progress, «Як заробити спори» as the main action when short.
  `flutter analyze` clean, `flutter test` 576 passed (new: pose/coverage, decode size, reduce motion, sheet states).
  Gallery scenes `39_item_sheet_*`. Not measured on a device (BLK-010).

## 2026-12-11 — owner request (Claude)
- UI-011: compact shop from the approved mockup — sideways shelf per group with framed items (markers unframed), live
  element beside the title, wallet plaque in the app bar. `PineFrame` shared by the shelf and the item card.
  `flutter analyze` clean, `flutter test` 579 passed (new: plaque → spores, one-row shelves, fade only on overflow,
  frames except markers, `ShelfGoods` fallback); large-font stress tests pass. Not measured on a device (BLK-010).

## 2026-12-11 — owner request (Claude)
- PERF-003: shop frame budget — shared 15-step/s clock instead of per-panel tickers (no frame on every vsync at rest),
  wall stops under sheets / other screens, 30 fps item photo, no blur / masks / advanced blends in the shop.
  `flutter analyze` clean, `flutter test` 585 passed (new `shop_perf_test.dart`). Not measured on a device (BLK-010).
- Removed the mockup renderer that landed on main via #254 (PR #256).

## 2026-12-12 00:34 UTC — scheduled cycle (Claude)
- The owner merged #252 (item card), #255 (compact shop), #256 (mockup file removed) and #257 (shop frame budget);
  main green; test APK on `android-latest` rebuilt 2026-12-11 21:11 UTC with all of them.
- State: PERF-003 marked done. No open agent PRs; no ready BACKLOG task in Claude's zone (CI-004g is Codex's; the rest
  waits for the owner — BLK-018 — or for device measurements — BLK-010).

## 2026-12-12 — CI-004h release action moved to Node 24 (Codex PR #260)
- Baseline: CI-004g PR #253 merged as `620a7f9`; current `main` was `ca0d7d1`. No open Claude PR overlapped the Android
  workflow or CI policy. Dependabot PR #24 still pointed to a 2026-11-22 head whose mutating release job was skipped.
- Branch `codex/ci-004h-release-action-node24` changes the sole `softprops/action-gh-release` reference from v2 to v3
  and adds a repository-wide major guard plus a mutation test. Release tag/name/body, prerelease/latest settings,
  file path, main-only condition and job-scoped `contents: write` permission are unchanged.
- Upstream v3 resolves to verified commit `88b78393`, declares `node24`, and retains every input used by `android.yml`.
  Regression-first policy rejected v2 as expected (45/46); after the update policy tests passed 46/46, all Node CI
  tests 77/77, repository workflow policy passed, YAML parsed 18/18, no self-hosted runner was found and
  `git diff --check` passed. Commit `dfb7dd5`; PR #260. Hosted head `ab2e23a` completed with 16 successful checks,
  4 expected skips and no failures; Android test APK built in 7m24s while the release publish job stayed skipped.
- The publish job is skipped on pull requests because it mutates `android-latest`. No workflow was dispatched, no
  release was published, and no deploy or auto-merge was performed.

## 2026-12-12 — owner requests (Claude)
- UI-012: trophy shelf fills the item-card frame (PR #259, merged).
- UI-013: sticky profile header with quick background switching (mockup approved). `flutter analyze` clean,
  `flutter test` 588 passed (new header tests: layout, pinned translucent state, quick backgrounds and equip). Not
  checked on a device. Merged as PR #261.
- UI-014: Recognize tab header — search + forest eye / basket / backpack (mockup approved). `flutter analyze` clean,
  `flutter test` 594 passed (new `recognize_header_test`: buttons and badges, eye → AI panel + history, backpack →
  offline sheet / percent / check, pinned translucent header on scroll, «Скасувати» while typing, reduce motion;
  a11y tap targets and contrast pass). Not checked on a device. Merged as PR #262.
- UI-015: profile — muted animated level background in the header (spores on a 15 fps shared clock), photo lowered,
  fixed points bar, compact cabinet, «Лісова скриня» buttons, light brown tab. `flutter analyze` clean, `flutter test`
  592 passed (new `profile_chest_test`; header test checks muted animated background, translucency, paused spores and
  an unchanged bar; spores test counts clock steps). Not checked on a device.

## 2026-12-13 — owner requests (Claude)
- UI-015: profile «Хатинка грибника» — one seamless owner-generated cabin picture (WebP, ≈770 KB with details), the
  profile buttons are owner objects on the tabletop in a checkerboard with kraft-paper tags, tap-only live lantern and
  cat, narrower trophy cabinet with a gear → «Задня стінка» switch stored only on this phone, wooden level bar. Removed
  the unused wooden-slice chest widgets and their test. `flutter analyze` clean; `flutter test` 601 passed (4 old chest tests removed with the widgets).
  Not checked on a device. PR #263.
- UI-016: friend profile shows the trophies in the same cabin scene (option A, owner 2026-12-13). `flutter analyze`
  clean, `flutter test` 601 passed (friend profile test checks the cabin, no gear, none of the owner's buttons, the
  gift snackbar without any request). Not checked on a device.
- UI-017: friend's table — share a pick, ask to be Guardian, group trip «скоро», gift; centred photo; full-width
  background (re-applied, it missed the #264 merge). `flutter analyze` clean, `flutter test` 607 passed (new
  `friend_table_test`: objects for friends only, centred, own-private-picks sheet → share request, empty sheet,
  Guardian invite with confirmation and no request when already asked or accepted). Not checked on a device.
- UI-017 follow-up: owner's standing lantern for «Наглядач», wall lantern without white leftovers, compact friend
  header fading into the cabin, strangers without the cabin. `flutter test` 607 passed. Not checked on a device.
- UI-017 follow-up: wooden name plate and kraft nick tag, no app-bar nick, level table tags, smooth header→cabin seam
  in own and friend profiles. `flutter test` 607 passed (friend table test checks level tags in two rows). Not checked
  on a device.


## 2026-12-13 — CI-004i setup-deno downgrade guard (Codex)
- Baseline: CI-004h PR #260 merged as `2dd9e168`; Claude UI PRs through #264 are also in current `main` `a82b96b`.
  No open `codex/*` or `claude/*` PR overlaps the CI policy or agent journals. B3.0b has completed its required
  observation interval, but the connected Supabase account still does not expose project `wrukmuxdbkbmkygfasai`,
  so production aggregates cannot be reviewed and delete mode remains disabled (BLK-017).
- Qualified `denoland/setup-deno@v2`: the current v2.0.5 tag resolves to verified commit `22d081ff` and declares
  `node24`. All seven active references already use v2; no workflow version or behaviour changes in this task.
- PR #265 from branch `codex/ci-004i-setup-deno-guard` adds a repository-wide major guard and a mutation test
  rejecting v1. Local checks: policy 48/48, all Node CI tests 79/79, repository policy passed, 18/18 workflow YAML
  files parsed, action inventory 7/7 on v2, `node --check` and `git diff --check` passed. Hosted head `d1ea1ae`
  completed with 15 successful checks, 3 expected skips and no failures; PR #265 merged as `5dc792e` and the
  post-merge Tests, Security and real-v1 integration workflows passed.
- Claude-owned Flutter/product work, production configuration, deploy/release workflows and the owner-gated
  autonomy workflow were not modified.

## 2026-12-13 — CI-004j autonomy setup-node moved to Node 24 (Codex PR #267)
- The owner directly authorized proceeding to the remaining CI-004 stage. PR #267 changes only the setup action in
  `codex-autonomy.yml` from v4 to v6; Node 22, the `CODEX_AUTONOMY_ENABLED == 'true'` job gate, schedule, permissions,
  secrets and every workflow command are unchanged. The workflow was not enabled or dispatched.
- Current `actions/setup-node@v6` resolves to verified upstream commit `2499707` (v6.5.0), declares `node24` and
  retains the used `node-version` and `cache` inputs. The policy exemption for the owner-gated workflow is removed;
  a mutation test rejects a legacy major there. Before the fix that new test failed with `Missing expected exception`.
- Local checks: policy 48/48, all Node CI tests 79/79, repository policy passed, workflow YAML 18/18 parsed,
  setup-node inventory 2/2 on v6, `node --check` and `git diff --check` passed. Hosted head `4b972fe` completed
  with 15 successful checks, 3 expected skips and no failures; PR #267 merged as `a701c74`, and the post-merge
  Tests, Security and real-handler integration workflows passed.
- Documentation was first reconciled for merged CI-004i PR #265 (`5dc792e`). Supabase, database, API, B3.0b,
  deploy/release behavior and Claude-owned Flutter/product files were not changed.

- UI-018: translucent navigation bar — parchment matte in Profile (cabin shows through on the tab root only), slightly
  transparent white elsewhere, buttons untouched. `flutter analyze` clean, `flutter test` 609 passed (new
  `nav_bar_test`: profile decoration and extendBody only at the root, pushed screen not extended, other tabs). Not
  checked on a device.

## 2026-12-13 — SEC-011 autonomy credential isolation (Codex PR #270)
- Baseline: CI-004j PR #267 merged as `a701c74` and SEC-010 PR #268 merged as `0b29597`; their `main` Tests,
  Security and real-handler integration passed, as did the #268 deploy. No open `codex/*` or `claude/*` PR
  overlapped this work.
- Found: `codex-autonomy.yml` gave the AI-controlled maintenance job both `OPENAI_API_KEY` and a write-capable
  `github.token` at job scope, while checkout persisted the repository credential. If the owner ever enabled the
  workflow, generated commands could push or create a PR directly instead of crossing a reviewable trust boundary.
- Done: PR #270 makes the workflow token read-only by default; the maintenance job has only `contents: read`, receives
  the OpenAI key only in the two required steps, checks out without persisted credentials and emits a binary patch.
  A separate publisher downloads and applies (but does not execute) that patch, scans it with Gitleaks, then receives
  step-scoped `GH_TOKEN` only for push/PR creation. Both jobs retain the owner gate and now require the `main` ref.
- Regression-first evidence: on the old workflow, 49/52 focused policy tests passed and the repository permission
  plus isolation contracts failed as expected. After the fix: focused policy 53/53; all Node CI tests 84/84;
  repository policy 18 explicit workflows / 3 reviewed top-level write scopes; YAML 18/18; JS syntax, Gitleaks patch
  scan, clean binary-patch round trip and `git diff --check` passed. Hosted head `fefa3cb` completed with 15
  successful checks, 3 expected skips and no failures.
- Safety: `CODEX_AUTONOMY_ENABLED` was not changed, the workflow was not dispatched, auto-merge remains absent, and
  no deploy/release, Supabase, database, API, B3.0b or Claude-owned Flutter/product code changed.
- Completion: after resolving the UI-018 journal conflict by preserving both records, final head `ab1f6d6` passed
  all hosted checks, including Android test APK; its release-publish job was skipped. PR #270 merged as `c3d13b4`
  on 2026-12-13, and post-merge Tests, Security and real-handler integration passed.

## 2026-12-14 — SEC-012 branch workflow credential isolation (Codex PR #282)
- Baseline: SEC-011 and its documentation follow-up were merged; current `main` was `276634b`. Claude PR #281 was
  the only open agent PR and touched profile files plus the UI-024 BACKLOG/PROGRESS records, not this implementation.
- Found: `ai-model.yml` and `twin-photos.yml` ran repository Python from `claude/**` branches in jobs with top-level
  `contents: write` and persisted checkout credentials. The AI branch build could also overwrite the shared
  `ai-model` release before merge; Twin Photos generation shared the same credential later used by `git push`.
- Done: PR #282 makes both workflows read-only by default and disables checkout credential persistence. The AI build
  uploads its validated output and a separate publisher, gated to `main`, receives `contents: write` and publishes
  fixed artifact names without checkout or repository-code execution. Twin Photos fetch emits a binary patch from
  its existing allowlisted paths; a separate publisher applies it without executing generated code, scans it with
  Gitleaks, and receives a step-scoped token only for the final push back to the source `claude/**` branch.
- Regression-first evidence: the new policy against the old workflows produced 55 passes / 4 expected failures.
  After the fix, focused policy tests passed 59/59, all Node CI tests 90/90, repository policy reported 18 explicit
  workflows / 1 reviewed top-level write scope, YAML parsed 18/18, both JS files passed `node --check`, and
  `git diff --check` passed. Hosted PR head `237e96a` completed with 15 successful checks, 3 expected skips and no
  failures. PR #282 merged as `a7545ae` on 2026-12-14.
- Safety: no workflow was manually dispatched and no Supabase, database, API, secrets, B3.0b or Flutter/product code
  changed. The normal post-merge push started the AI model workflow because its workflow file changed; Twin Photos
  did not run because `main` is outside its `claude/**` trigger. Run `49293016007` passed: read-only build 3m53s,
  isolated publisher 41s. Post-merge Tests, Security and real-handler integration also passed.
- UI-019: trophy cabinet with two themed shelves of four medals (finds & seasons / trips, friends & knowledge), wider
  cabinet in the cabin. `flutter analyze` clean, `flutter test` 609 passed (updated shelf grouping, four-per-shelf
  width and cabin width tests). Rendered own and friend profile at 412 dp; not checked on a device.
- UI-019 (cont., PR #271 was merged before this commit — moved to claude/cabinet-full-wall): full-wall cabinet with up to five medals per shelf, progress tag on the medal (lower shelves),
  lantern on the frame, «Прибрати трофеї» switch (phone only). `flutter analyze` clean, `flutter test` 611 passed
  (new: hidden-cabinet scene, hide switch persisted; updated width tests). Rendered at 412 dp; not checked on a device.
- UI-020: cabin window by season/time of day (owner's 12 pictures → WebP), lantern lit from evening, unlit lantern
  made from the lit one. `flutter analyze` clean, `flutter test` 615 passed (new `cabin_window_test`: season, day
  part, assets exist, scene picks the window and lantern by clock). Rendered winter evening/day and summer night;
  not checked on a device.
- UI-020 (cont.): cabinet hangs higher (top of the wall) and fully covers the window (window drawn only with
  «Прибрати трофеї»). `flutter test` 615 passed; rendered own and friend profile.
- UI-020 (cont.): level bar 6 dp lower in the own-profile header — closer to the trophy cabinet, not touching.
  `flutter test` 615 passed; rendered.
- Cycle 2026-12-14 00:34 UTC: #272 and #273 merged; main `037392f` green (Tests, Integration, Security, Android test
  APK); `android-latest` test APK updated 2026-12-13 21:54 UTC. Marked UI-019 and UI-020 done. No other agent PRs
  open, no ready task in Claude's zone.
- UI-021: owner's unlit lantern; lantern on the wall (not on the cabinet frame); window and lantern visible through a
  cabinet without back wall; trophies cached on the phone so the cabinet shows at once on start. `flutter analyze`
  clean, `flutter test` 618 passed (new: glass cabinet shows window/lantern, trophies cache saved without new labels,
  other account / sign-out). Rendered glass and hidden cabinet; not checked on a device.
- 2026-12-14 — UI-021: lit cabin lantern replaced with the owner's art (matches the unlit one), WebP 32 KB.
- 2026-12-14 — UI-022: profile nav bar brown gradient glass, 42 px opaque icons, cream/honey labels; flutter test 619 passed.
- 2026-12-14 08:34 UTC cycle — PR #275 (UI-021) merged; main green; no ready tasks in the Claude zone. UI-021 marked done.
- 2026-12-14 — UI-022 merged (PR #277); android-latest test APK updated 09:24 UTC.
- 2026-12-14 — UI-023: certificate in a frame on the cabin wall with a switch in the wall settings; flutter test 624 passed.
- 2026-12-14 — UI-023: certificate text enlarged (fewer words, full-width lines), long names wrap onto 2–3 lines.
- 2026-12-14 — UI-023: tapping the certificate only shows it enlarged (pinch zoom), no «До навчання»; switch renamed «Показувати сертифікат» in the trophy cabinet settings.
- 2026-12-14 — UI-023: certification analysed (server sets `knowledge_certified_at` only when every curriculum module — published or not — has a passed scored result; practice never counts; Learn refreshes the overview after a test). Client now keeps the date per account on the phone (`me_certified_at`) so the frame does not vanish offline.
- 2026-12-14 — UI-023: «Отримати нагороду» (+50 спор, once) on the enlarged certificate: migration `20261214120000_certificate_spores.sql`, SQL test `certificate_reward.sql`, `v1-quiz` GET/POST, Deno tests, client button; `reward_chains.sql` test 12 now expects 6 rules. `flutter analyze` clean, `flutter test` 629 passed; SQL and Deno tests not run locally (no Docker daemon, deno.land blocked) — CI runs them.
- 2026-12-14 12:34 UTC cycle — PR #278 (UI-023 certificate + one-time 50 spores) merged; main `5ac8778` green (Tests, Integration, Security, Deploy to Supabase, Android test APK). UI-023 marked done; BLK-024 raised (certificate needs all 7 modules, 2 published). No other agent PRs open, no ready task in Claude's zone.
- 2026-12-14 — UI-024: profile header spores drift at every scroll position; spores balance chip (tap → «Спори»). `flutter analyze` clean, `flutter test` 630 passed (new: balance chip, hidden when unknown; scrolled header keeps animating).
- 2026-12-14 — UI-025: trophy card and cabinet settings on a parchment sheet in a wood rim. `flutter analyze` clean, `flutter test` 632 passed (2 new).
- 2026-12-14 — UI-026: «Спори» on the attic (jar with golden glow and star pollen on the beam, three paper kinds for earn sheets, ledger history, brass note), shop in the workshop (shared `CabinRoom`). `flutter analyze` clean, `flutter test` 636 passed (4 new).
- 2026-12-14 — UI-026: shop groups without panel backgrounds (owner: «товар відразу на фон вкладки»): light outlined titles, oak shelves straight on the workshop wall; owner's workshop board art replaces the pine wall for error/guest panels. `flutter test` 636 passed.
- 2026-12-14 — UI-026: shop goods reworked for the workshop (oak frames, three per row on separate shelves, hanging kraft tags with serif name and price); panel art, wall painter and sun glints removed. `flutter test` 630 passed.
- 2026-12-14 — UI-026: price on the owner's brass plate nailed to the shelf edge, price engraved in Old Standard TT (OFL, subset 99 KB, `AppTheme.engraved`); names under the shelf. `flutter test` 630 passed.
- 2026-12-14 — UI-026: group titles burned into the workshop wall (dark charred letters on a lightly sanded patch); herb garland moved onto the ceiling beam between the tool rack and the lantern (CabinRoom `overlay`, goods scroll behind it). `flutter test` 630 passed.
- 2026-12-14 — UI-026: shelf rows sized per kind (`ShelfGoods.rowHeight`) — the shelf sits right under the burned title, the lantern stays beside it; burned-title patch spans the whole title. `flutter test` 630 passed.
- 2026-12-15 — UI-027: shop compacted (owner) — lantern, compass and postcards taken off the wall but kept in code (`parkedShopDecor`), group header is just the burned title, goods start higher; profile-tab nav bar more transparent and the shop/«Спори» pictures now show through it (`seeThroughRoute`, `PageDepthObserver.seeThrough`); red wax seals on «Як заробити» replaced by brass spore tokens (`SporeToken`). `flutter analyze` clean, `flutter test` 631 passed.

## 2026-12-15 — SEC-013 data publisher credential isolation (Codex PR #289)
- Baseline: `main` was `ad0ba88`; Claude PR #286 was open and conflicting, with only one-line BACKLOG/PROGRESS
  updates plus catalog/UI assets. The implementation and this state update did not alter or duplicate those records.
- Found: `catalog.yml`, `basemap.yml` and `trails.yml` executed generator/repository code in jobs that also held
  `contents: write` and mutated shared GitHub releases. Manual non-`main` runs of basemap, trails, forests and
  forest-type could also reach repository code that receives Supabase management credentials through the local
  public-config action; affected checkouts persisted their GitHub credential.
- Done: catalog, basemap and trails generators are explicitly read-only, check out without persisted credentials and
  hand fixed-scope artifacts to separate checkout-free publishers. Publishers are main-only, receive job-scoped
  `contents: write` and a step-scoped `GH_TOKEN`, and receive no production secret. Basemap publishing preserves
  per-region artifacts and now fails closed before any publication when its build matrix is incomplete. Every
  secret-bearing basemap/trails/forests/forest-type job is main-gated. Repository policy and mutation tests enforce
  producer/publisher isolation, main gates and checkout credential handling.
- Regression-first evidence: the new policy against the old workflows produced 61 passes / 4 expected failures.
  After the fix, focused policy tests passed 65/65, all Node CI tests 96/96, repository policy reported 18 explicit
  workflows / 0 top-level write scopes, YAML parsed 18/18, both JS files passed `node --check`, and
  `git diff --check` passed. Hosted PR #289 completed with 19 successful checks, 9 expected skips and no failures.
- Post-merge: PR #289 merged as `1490afe`. Tests, Security and real-handler integration passed. The normal `main`
  push triggered `Catalog photos` run `49556567000`: the read-only `photos` producer completed in 2m32s, and the
  checkout-free publisher downloaded its artifact and completed in 17s. The existing `catalog-photos` release was
  updated normally. Basemap/trails/forests/forest-type production jobs were not manually dispatched; their next
  owner/scheduled run remains the live validation of their isolated publication path.
- Safety: no Supabase/API/database/secret/B3.0b configuration or Flutter/product code changed. No workflow was
  manually dispatched, no deployment was initiated, and no auto-merge was enabled. Actors authorized to change
  workflow definitions remain governed by branch protection and GitHub Actions policy.

## 2026-12-15 — SEC-014 privileged workflow ref isolation (Codex PR #295)
- Baseline: SEC-013 was already merged. Claude PR #294 was reviewed as a separate UI/documentation change and merged
  before SEC-014; the SEC-014 implementation did not alter or duplicate Claude-owned product work.
- Found: Supabase deploy, Android Store, production smoke and admin reset accepted an arbitrary manual Git ref, then
  executed repository code with production credentials or mutation authority. Season replay exposed Supabase
  management configuration at workflow scope, including to same-repository pull-request code.
- Done: all privileged jobs are restricted to reviewed `main`; deploy, store, smoke and season-replay checkouts no
  longer persist the GitHub credential; admin reset credentials exist only on its mutation step. Pull-request season
  replay receives no production secret and uses its checked-in fallback, while database rules remain available only
  to the main manual path. Repository policy and mutation tests enforce each gate and credential boundary.
- Regression-first evidence: the new focused policy against the old workflows produced 67 passes / 7 expected
  failures. After the fix, focused policy tests passed 74/74, all Node CI tests 105/105, repository policy reported
  18 explicit workflows / 0 top-level write scopes, YAML parsed 18/18, both JS files passed `node --check`, and
  `git diff --check` passed. Hosted PR #295 completed with 16 successful checks, 3 expected skips and no failures.
  Its season-replay job completed successfully while `Rules from database` was skipped, proving the PR fallback path.
- Post-merge: PR #295 merged as `2a08d6b`. Tests, Security and real-handler integration passed. Because
  `.github/workflows/deploy.yml` changed, the existing push trigger automatically ran `Deploy to Supabase`
  (`49617505951`): fresh-database migrations, SQL/security tests, Flutter analyze/tests, Deno checks/tests and the
  deploy job all passed. SEC-014 contained no database migration, Edge Function or product-code change; the run
  deployed the current reviewed `main` state. No Android Store, production smoke, admin reset or season replay was
  manually dispatched.
- Safety: no secret value, B3.0b mode, production row, signing material or Flutter/product behavior changed. No
  auto-merge was enabled. Actors authorized to edit workflow definitions remain governed by branch protection and
  GitHub Actions policy.

## 2026-12-16 — SEC-015 Wave alerts OIDC ref isolation (Codex PR #299)
- Baseline: `main` was `550f7ac`; Codex documentation PR #296 and Claude PERF/UI PRs #297–298 were already merged.
  No Claude PR was open. This change does not touch Flutter or Claude-owned product files.
- Found: `wave-alerts.yml` allowed `workflow_dispatch` from an arbitrary selected branch. Its job executed that
  branch's repository script with job-scoped `id-token: write`. The Edge Function's claim checks protect its own
  audience, but do not restrict the workflow's generic ability to request GitHub OIDC tokens for other audiences.
- Done: the OIDC-capable job now fails closed outside `refs/heads/main`; checkout no longer persists the repository
  credential. The existing schedule and guarded runner remain unchanged. Repository policy enforces both controls,
  with mutations for a broadened ref gate and restored checkout credential persistence.
- Regression-first evidence: the new policy against the old workflow produced 75 passes / 1 expected aggregate
  failure reporting both missing boundaries. After the fix, focused policy passed 76/76, all Node CI tests passed
  107/107, repository policy reported 18 explicit workflows / 0 top-level write scopes, YAML parsed 18/18, both
  changed JS files passed `node --check`, and `git diff --check` passed.
- Merge and hosted verification: PR #299 merged as `2858fee`; its head completed 15 successful checks with 3
  expected skips, and post-merge Tests, Security and real-handler integration all passed. GitHub reports scheduled
  run `49690625408` as successful on branch `main` at SEC-015 head `9bde23c`, but its recorded 01:12 UTC creation
  predates the 03:28 UTC merge metadata. It is therefore not counted as the first unambiguous scheduled run after
  merge; the next schedule remains the live confirmation.
- Safety: no workflow was manually dispatched. No secret, API, database, B3.0b, signing, Android or Flutter/product
  behavior changed, and no auto-merge was enabled.
- 2026-12-15 — UI-028: «Запросити друга» sends a postcard (owner; lettering: Lobster greeting with a brush stroke, handwritten Caveat labels and code, QR on a perforated postage stamp with a postmark, plain card on cream paper; Old Standard, Lobster and Caveat licenses listed in the app): QR + code on the plain card or in a share-card frame bought in the shop; picker with «Звичайна» and the shop postcards, not bought — dimmed with a padlock and a «До магазину» hint; default — the postcard chosen in the profile. Shared as an image with the invite link. `flutter analyze` clean, `flutter test` 633 passed.
- 2026-12-14 20:34 UTC cycle — PR #285 (UI-026: «Спори» on the attic, shop in the workshop — goods on the wall, three per row, brass price plates, burned titles, beam garland) merged; main `d9e559e` green. UI-026 marked done. No other agent PRs open, no ready task in Claude's zone.
- 2026-12-15 — UI-029: «Друзі» redesigned as the cabin porch from the owner's art (things on the porch are the buttons; live steam, bell, lantern, fireflies, cat); friends list on the porch boards; see-through nav bar. flutter analyze clean, 634 tests passed. PR open.
- 2026-12-15 16:34 UTC cycle — PR #292 (UI-029: «Друзі» as the cabin porch) merged by the owner; its CI was green (17 passed, 5 skipped by CI rules). main CI running, the test APK is being rebuilt. No other open agent PRs; no ready tasks in the Claude zone (remaining items wait for owner decisions BLK-024, BLK-018, BLK-023 or device measurements BLK-010).
- 2026-12-15 — UI-030: porch friends from the mugs (count tag), porch floor to the bottom, sheets and invite/shared picks no longer under the nav bar (owner's phone screenshots). flutter analyze clean, 635 tests passed. PR open; steps/doormat art requested from the owner.
- 2026-12-15 — UI-030: owner's steps and doormat art in: steps under the porch (seamless join), large doormat by the door with the cat on it. 635 tests passed.
- 2026-12-15 — UI-030 merged (#294): doormat on the porch front, sheets open up to the table in cabin style, invite in cabin style. PERF-004 merged (#297): tab switches no longer rebuild every tab (test: 0 extra rebuilds instead of 6 per tab), image cache 200 MB.
- 2026-12-15 20:34 cycle — the invite commit (mushroom gradient, «Поділитись посиланням» sends the link with the postcard) was pushed after #294 merged; carried onto claude/invite-gradient from main as a new PR. flutter analyze clean, 636 tests passed.
- 2026-12-16 — PROD-004 (backend): cat gift — 2–5 spores once a Kyiv day, any room, accounts only (owner decision). Migration `20261216120000_cat_gift.sql`, `GET v1-me?cat=1` / `POST v1-me/cat-gift`, labels, ADR-021 §21.6.4. Checks run locally: migrations applied on a throwaway Postgres 16 with stub Supabase schema, `tests/cat_gift.sql` and `tests/certificate_reward.sql` passed (without the `process_reward_claims` call, which needs the full schema — runs in CI); Deno unit tests 373 passed (std assert mapped to JSR because deno.land is blocked here), `deno check` of v1-me / v1-quiz clean. PR open.
- 2026-12-16 — UI-031: «Навчання» as the mushroom picker's library from the owner's art (books on shelves with seal / ribbon / padlock, brass progress plaque, pinned note; quiz and review on the notebook page). flutter analyze clean, flutter test 637 passed (a11y stress: small phone, ×2 text, landscape). PR open.
- 2026-12-16 — UI-032 phase 1: animated rewards (spore coins fly into the jar, honey drops into the level bar, spending reversed; certificate, download bonus, quiz points, shop purchase wired). flutter analyze clean, flutter test 645 passed; frames rendered and checked on the profile background. PR open.
- 2026-12-16 — UI-032 review fixes (owner): drops into the existing profile level bar, spores into the shop balance plaque, jar bottom-left otherwise; points wait for the bar. flutter analyze clean, flutter test 645 passed; frames rendered on profile and shop.
- 2026-12-16 — UI-032: profile jar moved to the empty spot left of the photo (owner screenshot), shown above the certificate dialog too. flutter analyze clean, flutter test 646 passed; frames rendered.
- 2026-12-16 — UI-032 phase 2: one-time awards (first purchase / share / friend / hike / area / find / postcard / test, +20 per new level; owner's amounts) and the reward feed — every spore award plays as coins from the server feed with a «seen» mark. Migration `20261217100000_milestone_rewards.sql`, `GET v1-me?rewards=1`, `POST v1-me/rewards/seen`, `POST v1-me/milestone`; ADR-021 §21.6.5. Checks run locally: all migrations on a throwaway Postgres 16 (PostGIS, pg_cron, stub Supabase schema) — `milestone_rewards.sql`, `reward_chains.sql`, `cat_gift.sql`, `certificate_reward.sql`, `download_spores.sql`, `security_definer_privileges.sql` passed; Deno tests 644 passed, `deno check` clean.
- 2026-12-16 12:34 UTC cycle — #302 and #303 (UI-032 rewards: animations, one-time awards, reward feed) merged by the owner; main `c0b589d` green (Tests, Integration, Security, APK) and deployed to Supabase. Backlog statuses of UI-024/025/031/032 and PROD-004 synced with merged PRs. DOC-005: OpenAPI gained the cat, reward feed, milestone and certificate-reward endpoints; DB_SCHEMA gained `milestone_events` and `users.rewards_seen_id` (generated from a fresh local DB with all migrations). YAML parses (31 paths). PR open.
- 2026-12-16 — PROD-004 client part 1: animated cat in the profile cabin — sleeps by the stove, 3 taps wake it and claim the gift (spores fly from the cat), walks out and comes back to sleep; sprites from the owner's six clips via `tool/art/cat_sprites.py` (keyed, joined, foot-locked; ≈5.2 MB of animated WebP). flutter analyze clean, flutter test 666 passed; profile render checked. PR open.
- 2026-12-16 20:34 UTC cycle — #306 (cat in the profile) merged by the owner; main green. PROD-004 part 2a: the animated cat on the «Друзі» porch doormat, 3 taps → the same daily gift; old static cat removed. flutter analyze clean, flutter test 666 passed (+1 porch cat test); porch render checked. PR open.
- 2026-12-17 00:34 UTC cycle — #307 green, awaiting the owner. PROD-004 part 2b: the cat on the library rug (3 taps → the same daily gift); library picture no longer stretched on very tall screens. flutter analyze clean, flutter test 667 passed; library render checked on 412×915 and 412×1500. PR open (stacked on #307).
- 2026-12-17 08:34 UTC cycle — #307 merged by the owner; main 82d8c3a red: `download_bonus_test` failed in tearDown (temp dir «Directory not empty» — LocalStore still writing after the test), flaky, unrelated to the cat. Fix: tolerant temp cleanup, assertions unchanged. Test run 3× locally, all passed. #308 green, awaiting the owner. PR open.
- 2026-12-17 — PROD-004 part 3 (owner): the cat's own life — one cat, one room at a time, still while asleep, wakes and walks by itself, gift only when woken (then it leaves), meows when tapped while walking, no cat in a friend's profile. `CatLife` (time-based schedule saved between launches) replaces the per-room brain. flutter analyze clean, flutter test 675 passed; poses rendered in the profile (facing left and right). PR open.
- 2026-12-17 — PROD-004/UI-032 (owner): no cat for guests (profile, porch, library); no jar in the profile — spores fly to the «Спори» balance plaque (lit above the certificate dialog), no plaque on screen → coins only
- 2026-12-17 — UI-033 (owner): shop on the owner's new lavka picture (wall stretched to phone proportions), «Налаштування» in the workshop with parchment notes, library and settings open under the clear nav bar
- 2026-12-17 — UI-033 review (owner): shop goods fill their cell (3 per row, ×1.0…1.5 by screen width); settings buttons as ink stamps in brass rings, notebook rows, wooden «Завантажити», honey progress
- 2026-12-17 — UI-033 review (owner): garland removed from the shop and settings, content right under the beam (fixed CabinRoom double app-bar offset)
- 2026-12-18 00:34 UTC cycle — #312 merged, main green. UI-034 (owner request): map wallpaper dead zone ≈6°, full shift ≈20°, stronger smoothing; PR opened
- 2026-12-18 12:34 UTC cycle — #313 merged. UI-035 (owner): calm settings on light paper (no room picture, workshop asset removed); shop showcase scene waits for owner's art
- 2026-12-18 — UI-036 (owner): shop as a showcase scene on the owner's art — paintings, trophy shelf, spore chest, pin tin and postcard rack are buttons; each opens its goods on the plank wall; lavka picture removed
- 2026-12-18 — UI-036 (owner): kraft bag «Мої покупки» on the hook instead of the lantern — all owned goods in one panel, equip from there
- 2026-12-18 16:34 UTC cycle — #314 merged by the owner; #315 (UI-036 shop showcase) conflicted with it (removed asset constants, PROGRESS) — main merged in, resolved; no new PR (owner is reviewing #315)
- 2026-12-18 20:34 UTC cycle — #315 (UI-036 shop showcase) merged, main green, no open agent PRs. No backend/API changes since DOC-005, so no doc drift; stale BACKLOG statuses fixed (UI-033 #312, UI-036 #315, DOC-005 #305)
- 2026-12-19 — UI-037 (owner): settings «Сповіщення й дозволи» + «Менше анімації», first-run permission sheet (once, «Дозволити» / «Пізніше»); push off = token deleted + local flag; no server change
- 2026-12-19 — UI-038 (owner): porch roof (owner's art) above the friends porch instead of the flat band; rafters stand on the porch beam
- 2026-12-19 — UI-039 (owner): «Показати на карті» first in a friend's point card (map tab, camera, gold rings 7 s), Google Maps second; friends' points glow on the map
- 2026-12-19 — UI-039: «Точки від друзів» as the porch map (Hero from the wall) with pinned kraft notes on porch logs; place icon → our map
- 2026-12-19 — main red after #322 merge: friends porch shrank to 0 by day under the roof (non-Positioned empty box in the scene Stack); fixed + day/evening/night test
- 2026-12-19 — QA-010 (owner): hidden-bug audit — hike sunset by solar date at the route, terms/region picker/analysis overflows fixed, all gallery screens under small-screen / big-font / landscape stress test
- 2026-12-19 — QA-011 queued (owner): full suite on other dates (summer, New Year's Eve, 29 Feb) via `clock.now()` + `withClock`
- 2026-12-19 — QA-011: one app clock (`core/app_clock.dart`), `TEST_NOW` runs the whole suite on any date, guard test; suite run on now / 2027-07-15 12:00 / 2027-04-10 20:30 / 2026-12-31 23:50 / 2028-02-29 08:00
- 2026-12-19 20:34 cycle — no open Claude backlog task (B8 waits for owner scope); PROD-004 status corrected to done (#310 merged); PR #327 green, awaiting review
- 2026-12-20 — UI-040 (owner): cat gift from midnight — first wake of the day always gives spores; friends / learn / friends' points / spores / avatars work offline from the last saved answer; tabs cross-fade 170 ms, inner screens 220 ms
- 2026-12-20 — UI-041 (owner): room pictures decoded in the background after start; bottom tabs — new tab at once underneath, old one fades out on top after the new one painted (no white flash)
- 2026-12-20 — UI-041 (owner): the map starts in the background 2 s after app start (preloaded branch + gate), opens at once
- 2026-12-20 — UI-042 (owner): «Розпізнати» on the owner's moss; mini cards tinted from the bottom by edibility (danger first) and grown over with moss on all four sides; expanded card unchanged
- 2026-12-20 — UI-043 (owner): «Розпізнати» nav bar — frosted moss-green glass; moss background muted; moss pictures pre-decoded with the room art
- 2026-12-20 20:34 UTC cycle — #334, #336, #338 (UI-042/043 «Розпізнати» on moss) merged, main green; no open Claude backlog task (B8 waits for owner scope); stale statuses fixed (QA-010 #326, UI-043 #336/#338)
- 2026-12-21 — UI-044 (owner): «Розпізнати» mini card colours about twice as strong, full colour holds above the moss
- 2026-12-21 — UI-045 (owner): mini card thumbnails cropped around the mushroom (135, found by two local models, 4 fixed by hand) — centred and whole; new thumbs-c.tar
- 2026-12-21 — PERF-005 (owner question): catalog photos decoded to their frame (small thumbs 0.12–0.39 MB instead of 0.73, blurred backdrop 96 px instead of the full photo)
- 2026-12-21 08:34 UTC cycle — no red CI on agent PRs (#346 green, #347 running); no open Claude backlog task (B3.10 modules / B8 / B9.6d frames wait for the owner); UI-044 status → done (#340)
- 2026-12-21 — UI-046 (owner): «Безпека» in three zones on a topographic map, call buttons under SOS, pulsing air alert, frosted dark-green nav bar
- 2026-12-21 — UI-046 (owner): «Похід» moved to «Карта» (button + card from the bottom); «Безпека» keeps a state row
- 2026-12-21 12:34 UTC cycle — #347, #348 merged, main green; no open agent PRs; no open Claude backlog task (B3.10 modules / B8 / B9.6d frames wait for the owner); UI-046 and PERF-005 statuses → done

## Final report (2026-12-22 00:34 UTC — end of the owner's absence 2026-11-22 → 2026-12-22)

**How it ran.** Scheduled cycle every 4 hours (`trig_01Bc28cWHYwhYc8uHrE2t8iF`) plus direct owner requests in the
same session. Every change went through a `claude/*` branch and a PR to `main`; nothing was pushed to `main`,
force-pushed, auto-merged or deployed by the agent; no secrets, paid infrastructure or production data were touched.
The scheduled task is disabled by this run.

**Numbers (PRs merged into `main`, 2026-11-22 … 2026-12-22).** 235 in total: 163 from Claude branches
(#109 … #349), 67 from Codex branches, 5 other. 4 Claude PRs were closed without merging (superseded).

**What was built (Claude zone: UI / PERF / PROD / WEB / DOC).**
- Product backlog: B2.4 «poisonous never», B3.8 confirmations, B3.10 «Навчання» (server + modules 1–2), B3.11
  «Знайшли?», B6.1 data copy, B9.4–B9.6 sharing, invites, spores, shop and its art, trophies, cabin profile.
- Look and feel: profile cabin and its rooms (shop, «Спори», settings, library), friends porch with postcards,
  cat with the daily gift, «Розпізнати» on moss with tinted mini cards and centred thumbnails, «Безпека» in three
  zones on a topographic map, frosted nav bars, smooth tab switching.
- Performance: steady shop frame rate, fast tab switching, images decoded to their on-screen size, map preloaded.
- Offline: learn, friends and shared picks work without internet; «Похід» moved to «Карта» (ADR-022 §22.3 note).
- Quality: full Flutter suite green at every merge (953 tests at the end); a11y and layout stress tests kept green.

**Waiting for the owner (see BLOCKERS.md).**
- BLK-023 — scope of group trips (B8).
- BLK-024 — «Навчання» modules 3–7 (certificate needs all 7; written one at a time on request).
- B9.6d — images for the 3 share-card frames.
- BLK-018 — rating points onto chains of checks.
- BLK-006 / BLK-011 — iOS release and Android store signing; BLK-007 staging project; BLK-009 legal/product
  checks before publication; BLK-010 checks on a real device; BLK-017 photo auto-deletion still in dry-run.

**Open agent PRs at the end:** none. `main` green.

- 2026-12-22 — UI-047 (owner): big opaque nav icons (42 px, idle slightly desaturated) on every tab, not only «Профіль»; tab label colours unchanged. Full suite 953 passed.

2026-12-22 — UI-048 (owner): «Прогноз» restyled as «Планшет лісника». Generated forest-floor art is cut into
the visible pieces only (top / bottom / side strips + a 92×170 blurred middle; ≈3 MB decoded instead of ≈6.3 MB);
paper sheet with a metal clip, generated moss and grass creeping over its edges; minimap in a wooden frame with
brass corners, «Ліс ⌄» legend collapsed under the map, «Уточнити ліс» on the map; yellow note with the day,
probability (server label), handwritten weather and the animated WeatherScene polaroid; hazards and the
mushroom verdict always visible, the rest under «Погода докладно»; day tabs show dates («Ср 11») with
«сьогодні / завтра»; action icons now have labels; delete moved into the area pencil menu; find lines under
the map removed (PO). Frosted brown-green nav bar on the tab, background under it only on the tab itself.
Tests: full suite 954 passed, flutter analyze clean.

2026-12-23 — PERF (owner), «Прогноз»: the weather scene was repainting the whole picture 60×/s forever (also off-screen
and under the frosted nav bar, which re-blurred every frame). Now static layers (sky; trees + ground) are drawn once in
their own RepaintBoundary, only moving parts repaint, ≤30 fps from a shared FrameClock, and no frames while the scene is
scrolled off-screen, on another tab or with reduced motion (`OnScreenPhase`). Fog without MaskFilter.blur. Mushroom
stickers and basket bob on the minimap: a few cycles after a new day / tap, then still (were endless). Forecast art
trimmed to what is visible: side strips 56 px, bottom piece 0.6×, moss strip and corner resized — decoded 5.1 → 3.5 MB.
Tests: new test/forecast_perf_test.dart; full suite 958 passed, flutter analyze clean.

2026-12-23 — PERF (owner), map / alert / memory / catalog (stacked on #356):
- Map: the golden glow under friends' points breathed forever (11 MapLibre calls/s + full map redraw while any shared point
  existed). Now `SharedGlowBreath`: 3 breaths after the tab opens, a new shared point appears or the user jumps to a point,
  then a steady glow.
- Safety: the air-alert pulse was an endless 60 fps ticker (re-blurring the frosted nav bar every frame for hours). Now
  ≤20 fps from a shared FrameClock and only while on screen (`OnScreenPhase`).
- Memory: room art warm-up split — main tabs at start; friends/shop/learn/spores only after the first visit to «Профіль»
  (≈45 MB not held by people who never open it); the certificate (6 MB) is no longer warmed for everyone.
  Porch open/closed could not be cropped: the two pictures differ over ~40 % of pixels, not just the door.
- Catalog: the 1.1 MB JSON is unzipped and parsed in `Isolate.run`, not on the UI thread.
Tests: test/perf/map_alert_perf_test.dart, updated room_art_warmup and safety_content tests; full suite 962 passed,
flutter analyze clean.

2026-12-24 — UI/PERF (owner), «Прогноз»: sheet as lazy blocks, compact top, weather note first:
- Perf (PO: scrolling and opening were slow): the whole sheet was one ListView item, so opening built and painted every block
  (header, map, note, days, species cards) plus ~30 moss/grass widgets, even far below the screen. Now `PlanshetSliver`:
  paper (`kPlanshetPaperDecoration`) and moss/corners/clip (`PlanshetEdgeDecoration`, one painter, only visible tufts,
  FilterQuality.low) are `DecoratedSliver`s; content blocks are `SliverList` items (own RepaintBoundary, built lazily,
  kept alive after first build so note/cards/minimap keep their state).
- Top (PO: «зверху багато пустого місця»): no AppBar band — «Прогноз» and «Поділитися» sit in a 48 dp row beside the clip
  (`ForecastTitleRow`); area tiles 60 → 54 dp; areas start ≈29 dp higher.
- Weather note moved before the minimap; weather «photo» ≈46 % of the note width (variant B, ≈154×129 on a 412 dp phone).
Tests: new test/forecast_sheet_lazy_test.dart (≤8 of 40 blocks built at open, no content repaint while scrolling, kept
alive; note above map; photo share; title row); gallery shot 02b_forecast_full; full suite 969 passed, analyze clean.
2026-12-25 — UI (owner), «Прогноз» follow-up (PR #358): stale banner shortened to one line («Старий аналіз — натисніть
«Оновити».» / «Прогноз від 12.11 — оновиться з інтернетом.»; the ⟳ glyph was missing in the font); weather «photo» widened
to ≈54 % of the note and reaching its right edge (`kWeatherPhotoBleed`), ≈180×145 dp on a 412 dp phone. Full suite 969 passed.
2026-12-25 — UI (owner), «Прогноз» first screen (PR #358): days, note, whole map and nav bar fit on the first screen
without changing area tiles, weather photo or fonts. «Прогноз» moved onto the paper beside the clip (no band above the
sheet); day strip right under the areas (tiles 104 → 90 dp) with ⟳ «Оновити аналіз» and «Поділитися» at its end; best day
= ★ on its tab; weather advice beside the photo, details open by tapping the note; stale/offline state = orange label on
the note (separate banners and the «Сьогодні: N з 5» line removed; the limit is in the «Оновити аналіз?» dialog);
▶ «По днях» and ⤢ «Показати на карті» on the minimap. `FitAboveBar`: on short screens the map square shrinks just enough
to end above the nav bar (412×915: 356 dp, unchanged; 393×852: ≈286 dp). Tests updated + 2 new layout tests; full suite
970 passed, analyze clean.
2026-12-25 — UI/PERF (owner), «Прогноз» on the PO's phone (PR #358): map shrank and «Уточнити ліс» overlapped «Ліс»;
ⓘ OpenStreetMap was hidden under «По днях». Fixes: temperature in the note = range only («0°…9°»), «у середньому за
тиждень» moved into «Погода докладно»; «Уточнити ліс» = ✎ next to «Ліс» on the map; ⓘ top-right under ⤢; FitAboveBar
builds the map once with its final size (before: full size, then shrunk → snapshot cache miss → MapLibre loaded twice);
minSide 180, and full width when even that would not fit (360×640); no-mid-word breaks via `WholeWordsText`
(«ймовірніст-ь», «Ділянк-а»); nav labels one line, text scale ≤1.2; backdrop centre image removed (bg_blur).
Screen sizes rendered (360×640, 360×780, 393×852, 412×915, 430×932, 412×915 ×1.3, full-height at 360/393/412/×1.3):
no overflow; map above the nav bar except 360×640. Perf: CPU per frame measured in tests (build+layout+paint) — open
≈75 ms for the sheet in debug, scroll ≈2–3 ms, the only constant work is the 30 fps weather animation (~1 ms/frame);
GPU can't be measured here → hidden «Лабораторія продуктивності» in settings (7 taps on the sign): frame graph +
switches for nav blur, moss/grass, weather animation, minimap, backdrop. Full suite 974 passed, analyze clean.

## 2026-12-25 — Pre-release audit documentation

Published the [public audit snapshot](../audits/2026-12-25/AUDIT_SUMMARY.md) for `da40a9e`.
The 16 AUD identifiers link to acceptance criteria. The release decision for that revision is NO-GO.
[Commands and results](../audits/2026-12-25/AUDIT_TEST_EVIDENCE.md) distinguish CI, local checks and pending device validation.
No application, migration, workflow or deployment changes.

## 2026-12-25 — AUD-001 · Guardian SOS

The SOS screen distinguishes a pending request, rejection, unknown outcome, server acceptance
and the absence of recipients. Closing the screen leaves the server alarm alone.
Manual retries use the same hike and SOS revision. Cancellation advances the revision.
See [API](../API.md) for compatibility and status meanings.

`node --experimental-transform-types --test supabase/tests/v1/guardian.test.ts`
passed 16/16 in an offline scratch copy with Node test/assert adapters and live I/O disabled.
On `e0c8186`, `deno test --node-modules-dir=none --no-check --allow-net --allow-read --allow-env supabase/tests/ supabase/functions/_shared/`
passed 649/649. `deno run --allow-net --allow-env --node-modules-dir=none scripts/ci/integration/v1-smoke.ts`
passed 30/30 against a fresh local Supabase stack, including concurrent SOS and cancellation.
`flutter analyze` and the Android test APK build passed. The cancellation widget test now
advances the fake clock before awaiting the Dio request. See [PR #361](https://github.com/bronukgroup123-huy/desktop-tutorial/pull/361)
for the final `flutter test` and `flutter test --no-pub` runs. No production changes or real
SOS, push, Telegram or emergency calls. Device delivery remains a separate release gate.

## 2026-12-25 — Server-only writes for `public.users`

Migration `20261225220000_users_server_only_writes` removes the unused client write grants and policy
from `public.users`. Reading one's own row, Edge Functions, ledgers, triggers and existing rows are unchanged.
New regression test: `supabase/tests/users_write_access.sql` (fails before the migration, passes after it).

`supabase migration up --local` on a populated database left row contents identical; `supabase db reset`
applied all 100 migrations. All 43 files in `supabase/tests/*.sql` passed with `psql -v ON_ERROR_STOP=1`.
`deno test --no-check -A supabase/tests/ supabase/functions/_shared/` passed 649/649.
`scripts/ci/integration/v1-smoke.ts` passed 30/30 (handlers served by a local dispatcher, not the
edge-runtime container). `check-rating-ledger-concurrency.sh` passed. No Flutter changes. Not deployed.

## 2026-12-25 — AUD-003, AUD-006 · Guardian delivery and hike tracking

Server: migration `20261225230000_guardian_outbox` queues SOS and "no answer" alarms together with the hike
status change; `v1-guardian-tick` retries every minute until a provider accepts them. The owner is told when
the last Guardian leaves an open hike. `hike_start` creates a hike and its Guardians in one transaction.
Client: an expired token is refreshed once and the request repeated within the same session; the offline cache
uses the same session boundary. The track recovers after a wrong GPS fix. The hike card shows when the server
gets no new location and when nobody is watching; a last-known position shows its age.

New tests: `supabase/tests/guardian_outbox.sql`, cases in `guardian.test.ts`, `api_client_test.dart`,
`safety_hike_test.dart`, `guardian_test.dart`, `safety_test.dart`. `supabase db reset` applied all 101 migrations;
44/44 SQL files passed; Deno 654/654; `v1-smoke.ts` 30/30 (local dispatcher); `flutter analyze` clean;
`flutter test` 990/990. Background behaviour on a locked phone still needs a device check. Not deployed.

## 2026-12-25 — Honest air-alert status and poisoning advice

`v1-air-alerts` reports `available: false` when the source answer has an unknown shape, alert type or oblast;
a known alert in the requested oblast still wins. The app says "no alert" only for data up to 10 minutes old,
keeps a known alert for up to 3 hours, then shows "unknown" with the time of the last data. The poisoning guide
no longer points to recognition and says why not to rely on it (server text and bundled copy).

Tests: `safety.test.ts`, `air_alerts_offline_test.dart`, `safety_content_test.dart`. Deno 655/655,
`flutter analyze` clean, `flutter test` 992/992. No migrations. Not deployed.

## 2026-12-25 — AUD-007, AUD-008, AUD-009 · Recognition model integrity and "unclear" result

Model files are stored under content-based names and a bundle becomes active only when its manifest is written
after every file is verified, so an interrupted update leaves the previous version working. Files from older app
versions are checked once by sha256 and reused. Resuming works when the server ignores Range. Label, print and
manifest counts must match, otherwise recognition does not open. When even the first candidate is below the
existing "possible" level (0.12), the app names no species and warns that the mushroom may be poisonous.

Tests: `ai_model_test.dart` (25 repeated runs clean), `ai_model_stream_test.dart` (local HTTP server),
`recognition_test.dart`. `flutter analyze` clean, `flutter test` 1000/1000. No server changes. Not deployed.
AUD-009 stays open: the threshold needs the owner's approval on an independent set of field photos.

## 2026-12-25 — Guardian alarm channel readiness

Server: `GET v1-guardian` returns `alerts_ready` / `alerts_label` for each accepted Guardian and `my_alerts` for a
person who watches someone; `test_alert` sends a trial alarm to the caller only. `DELETE v1-friends/push` removes
the caller's own device. Urgent pushes name the Android channel `guardian_alarms`.
Client: the push token is registered on every launch, on token change and on resume (`pushSyncProvider`), and
removed on sign-out, when notifications are switched off, or when the phone forbids them. Alarms are shown while
the app is open. The Guardian card and the hike start sheet warn when an alarm cannot be delivered.
CI: the store bundle fails when the Firebase config is missing or belongs to another package.

Tests: `guardian.test.ts`, `friends.test.ts`, `push_sync_test.dart`, `guardian_test.dart`,
`check-android-signing.test.mjs`. Deno 664/664 (together with the next entry), `v1-smoke.ts` 30/30 (local
dispatcher), `flutter analyze` clean, `flutter test` 1007/1007. No migrations. Not deployed. Real pushes on
a phone and the server secret `FIREBASE_ENABLED` were not checked.

## 2026-12-25 — `v1-forecast` follows the `v1-analysis` access rules

The legacy endpoint stays for old builds and now shares `takePointForecast` with area analysis: the point must be
inside the caller's own area, days 4–7 need Pro, each call uses one analysis of the area's daily limit, and a
failed forecast returns it. An impossible calendar date gets 400 instead of 500. The current app does not call it.

Tests: `forecast.test.ts` (handler with mocks), a synthetic run against local Supabase. Deno 664/664,
`v1-smoke.ts` 30/30. No migrations, no Flutter changes. Not deployed.

## 2026-12-25 — Privacy of public points and point shares

Migration `20261225233000_pick_privacy.sql`. Nearby public points of one author (up to 500 m, deleted included)
share one 300–500 m shift; without a neighbour the shift is derived from the author and a ~1 km cell instead of
the point id. Existing public points are aligned once (`display_geom` only, the exact `geom` is untouched).
`confirm_pick` checks distance last, after photo, device and pair-limit checks. Publishing a private point ends its
friend shares; the app says so before publishing.

Tests: `pick_privacy.sql`, `point_shares.sql`, `fuzz.test.ts`, `picks.test.ts`, `picks-edit.test.ts`,
`share_pick_test.dart`. Clean `supabase db reset` (102 migrations), SQL 45/45, upgrade with 40 existing points,
Deno 666/666, `v1-smoke.ts` 30/30, `flutter analyze` clean, `flutter test` 1007 of 1008 with one failure in the new
test itself (tap before the scroll settled), fixed and rerun with `pick_edit_test.dart` 16/16. Not deployed. Points of different authors at one place still have independent
shifts; keeping the shifted point inside the forest (ADR-019 §19.6) is not implemented.

## 2026-12-25 — Weather outage no longer costs an analysis

Open-Meteo requests have a 6 s limit each and 12 s for all attempts (terrain requests 5 s). When there is no
weather for any day, `v1-analysis` and `v1-forecast` answer `503 weather_unavailable`, return the used analysis,
keep the stored forecast, and a new area is not left behind without a result. The fallback text names the missing
weather instead of "no species passed the filter".

Tests: `weather.test.ts`, `fallback.test.ts`, `analysis.test.ts`, `forecast.test.ts`; a live local run without
access to Open-Meteo: 503, usage 0, no area. Deno 671/671. No migrations. Not deployed.

## 2026-12-25 — Find photos are written only through signed upload links

Migration `20261225234000_pick_upload_limits.sql` drops the client insert, update and delete policies of
`mushroom-photos` (reading own drafts stays) and adds `take_pick_upload`: 30 different files per person in
24 hours, a retry of the same file is free. `POST v1-picks/upload-url` answers `429 upload_limit_reached`.

Tests: `rls_storage_picks.sql`, `pick_upload_limits.sql`, `picks.test.ts`; live local Storage: direct upload and
delete refused, signed upload and its retry 200, 35 parallel requests gave exactly 30 files. `v1-smoke.ts` 30/30.
Not deployed. Orphan clean-up in production is still a dry run (BLK-017, owner).

## 2026-12-25 — Private data on the phone belongs to one account

The hike with its track, the Guardian session, the rescue card, the checklist and the recognition history are stored
per account (`data/local/account_store.dart`). Another person who signs in on the same phone starts empty; the owner
finds the data again after returning. A lost session does not stop a running hike; signing out does, after a warning.
Deleting the account also erases its data on the phone. Signing out clears the home-screen widget. Data saved by
older versions goes to the signed-in account (or the owner of the cached profile), otherwise it is removed.
Android cloud backup and device transfer no longer include app files or the widget texts.

Tests: `account_data_test.dart`, `profile_test.dart`, `test_android_auth_backup.py`; Flutter 1017/1017 (two parallel
halves), `flutter analyze` clean. Not checked on a real phone (backup and restore, home-screen widget). Not deployed.

## 2026-12-26 — Request limits per person, knowledge-test reports and attempts

Signed-in endpoints count requests per person; the limit per address is ten times higher (`requireLimitedUser`).
Migration `20261226100000_quiz_and_limits_hardening`: only reports from registered people hide a question, at most
10 reports a day per person, and a module always keeps enough questions for a full attempt; one open scored attempt
per module; request counters are kept for a day (cron `rate-limit-cleanup`).

Tests: `rate-limit.test.ts`, `knowledge_tests.sql`, `ip_rate_limit_endpoints.sql`; clean `db reset` (104 migrations),
SQL 46/46, Deno 672/672, `deno check` of all v1 functions. Whether the hosting gateway sets the client address
itself is not verified (needs staging).

## 2026-12-26 — An unsent find stays on the phone

The new-find form stores the photo, place, time and choices on the phone as soon as it opens
(`features/picks/pick_drafts.dart`, one directory per account) and removes them when the server accepts the find.
Without a connection the form closes with a clear message; the map shows «Не надіслано: N». Sending again uses the
same `client_id`, so there is no duplicate. Retaking the photo also takes a new location. The species list is
available offline after it was loaded once. Deleting the account deletes unsent finds.

Tests: `pick_drafts_test.dart` (offline, restart, send once); Flutter 1024/1024, analyze clean. Not checked on a
real phone. Finds are not sent automatically in the background.

## 2026-12-26 — Tables are written only by the server; indexes for account deletion

Migration `20261226110000_server_only_table_writes`: client roles lose write privileges on every table and sequence in
`public`, including future ones; reading and RLS policies are unchanged. The app never writes tables directly.
Thirteen indexes cover foreign keys used when an account, a pick, an area or a hike is deleted.

Tests: `server_only_table_writes.sql` (fails without the migration), `rls_guardian_sessions.sql` adjusted: a direct write
is now refused even for own rows. Clean `db reset` (105 migrations), SQL 47/47, Deno 672/672, `v1-smoke` 30/30, 40
parallel requests by one person → 30 accepted, a second person on the same address is not affected.

All open release work is now listed in `docs/agent/RELEASE_TODO.md`.

## 2026-12-27 — The photo of a find is checked, and only the photo can be reported

Owner decision (ADR-018 §18.4): a public find needs a photo checked by the on-device model. «Not a mushroom» cannot be
published; an unsure result or another species is published with «Вид не підтверджено»; without the model the find is
saved as private and can be published from its card later. The server requires the same, so older apps can only save
private finds. A foreign public photo can be reported with one of four reasons; three registered people hide the photo
from everyone but the author. The pick, its status and the rating do not change.

The text comparison let most ordinary photos through (38 of 200 rejected), so a small linear gate on the same model's
vector decides «mushroom or not» (`scripts/mushroom_gate`): on held-out photos 434 of 435 mushroom photos pass (the
rejected one is a drawing), 339 of 380 other photos are rejected, 16 still pass as mushrooms.

Migration `20261227100000_pick_photo_check_reports`; `POST /v1-picks/{id}/photo-report`. Tests:
`pick_photo_check_reports.sql`, `picks*.test.ts`, `pick_photo_check_test.dart`, `recognition_test.dart`; clean
`db reset` (106 migrations), SQL 48/48, Deno 680/680, Flutter 1036/1036, analyze clean, `v1-smoke` 35/35. Not checked on
a real phone.

## 2026-12-27 — A photo without a mushroom earns nothing

Owner decision: when the on-device model says «not a mushroom», the private pick is saved, but gives no rating point and
does not count for trophies or the spores for finds. An unsure or unchecked photo and earlier picks count as before; what
was already earned stays. The app says so when the pick is saved. Migration `20261227110000_not_mushroom_no_rewards`
(one rule, `pick_photo_counts`, in four places).

Tests: `not_mushroom_no_rewards.sql` (fails without the migration), `pick_photo_check_test.dart`; clean `db reset` (107
migrations), SQL 49/49, Deno 680/680, Flutter 1036/1036, analyze clean.

## 2026-12-27 — A photo without a mushroom is not a find; how picks affect the forecast

Migration `20261227120000_not_mushroom_not_a_find`: a pick where the model says «not a mushroom» no longer changes the
trust in «Знайшли?» answers and is left out of «Ваші знахідки тут збіглися з прогнозом». Correction to the earlier note:
such private picks never changed the forecast level itself. Checked on the real functions: only picks confirmed by people
do (3 of a species within 10 km in 7 days → one level up); private and unconfirmed public picks do not. B3.9 in
`BACKEND_PLAN.md` described another behaviour and is corrected; open questions are in `RELEASE_TODO.md`.

Tests: `trip_feedback.sql`, `rls_area_finds.sql` (both fail without the migration), `crowd_counts.sql`; clean `db reset`
(108 migrations), SQL 49/49, Deno 680/680.

## 2026-12-27 — The forecast counts people, not picks; honest text about answers

Owner decision. Migration `20261227130000_crowd_counts_authors`: a species level goes one step up only when confirmed
finds nearby belong to at least three different authors in 7 days; several picks of one author count once. The
«Знайшли?» text and one quiz explanation no longer promise that answers tune the forecast (calibration is off).

Tests: `crowd_counts.sql` (fails without the migration), `crowd.test.ts`, `trip-feedback.test.ts`; clean `db reset` (109
migrations), SQL 49/49, Deno 680/680.

## 2026-12-27 — PR #364 deployed; migrations wait for the tests again

The owner turned off the production auto-deploy of the Supabase GitHub integration. After the merge the six migrations
were still pending when `deploy.yml` reached them, and it applied them after the tests passed (17:29 UTC). All 17 Edge
Functions were deployed, the test APK was rebuilt. Nothing was checked on a real phone yet.

All checks that need a real phone are written down step by step in `docs/agent/PHONE_CHECKS.md` (24 items, 19 before the
release). The old `mushroom-radar.apk` is still in the release: this session may not edit releases (HTTP 403), the owner
removes it.

## 2026-12-27 — End-to-end API coverage and exact dependency versions

- `v1-smoke.ts` now calls all 45 operations of `openapi/v1.yaml` against real handlers and a migrated database (79 checks,
  was 35), including a real photo upload, area analysis on synthetic weather, friends, sharing and account deletion. It
  fails when an operation is not called, never succeeds (one listed exception) or returns an undocumented status; seen
  failing with an extra operation in the spec.
- The spec was wrong twice: device registration is `/v1-friends/push`, and `GET /v1-me` can return 403.
- GitHub Actions use commit SHAs, Python packages `==`, server imports exact `npm:`/`jsr:` versions; `deno.lock` is
  regenerated and checked with `--frozen`. `check-workflow-permissions.mjs` enforces all of it.
- Editing `ai-model.yml`, `catalog.yml` or `twin-photos.yml` no longer starts a build that publishes from `main`.
- Local: smoke 79/79, Deno 680/680, `deno check` clean, forests 11, trails 5, `scripts/ci` tests pass. Not run: the AI model
  build with the pinned Python versions.

## 2026-12-27 — «Розпізнати» uses the mushroom gate

`AiRecognizer.recognize` and `checkFind` share one rule. On the held-out photos the screen named a species for 236 of 380
photos without mushrooms, now for 13; all 428 mushroom photos that got a name still get one. With several frames one clear
frame is enough. `recognition_test.dart` fails on the old rule. Not measured: close-ups of stems and cuts, a real phone.

## 2026-12-27 — Negative reports removed from the forecast

Nothing creates them and «не знайшли» does not change the forecast (owner decision), so the branch that lowered a level is
gone from `crowd.ts`, and `crowd_counts` no longer returns `negatives` (migration `20261227140000`). A row with
`is_negative` still never counts as a find. Visible forecasts do not change. Local: clean reset 110 migrations, SQL 49/49,
Deno 677/677 (three tests of the removed branch deleted), `deno check` clean, smoke 79/79, Flutter 1037/1037, analyze clean.

CI on PR #365 first failed: `v1-smoke.ts` used the signed upload URL as is, and served functions know Supabase by an
internal host (`kong:8000`). The test now keeps the path and token and uses its own API address; reproduced locally with
a different host name on the server side, 79/79.

Then `pick_drafts_test.dart` failed in one of two CI runs of the same commit: the form writes the draft by itself and the
test waited a fixed 40 steps. It now waits for the draft itself (up to 20 s). With 1.5 s added before every draft write the
old test fails 3 of 7, the new one passes 7 of 7; full suite 1037/1037. Test only, the app is unchanged.

Next run: `supabase db start` failed with «bind host port 0.0.0.0:54322: address already in use» before any migration ran.
54322 is inside the Linux ephemeral range, so an outgoing connection can hold it. Both workflows now reserve 54320-54329
first; reproduced in a separate network namespace (bind fails without the reservation, works with it).

## 2026-12-28 — Remaining audit tasks

- SOS never closes by itself; the last place and track stay until someone closes it. Labels and the text for 112 carry the
  date when it is not today (`20261228100000`, ADR-022 §22.8).
- Spores: a debit below zero is an error instead of a hidden debt (`20261228110000`). The map download bonus stays as is:
  accounts only, +10 once per item (at most +30), cosmetics only (`docs/REWARD_CHAINS.md`).
- Dropped `mushroom_picks.is_negative` (`20261228120000`, stops if any row is true) and the unused `picks-list.ts`.
- «Вхід через Apple — скоро» removed, texts say Google only (`20261228130000`).
- Owner can list and restore hidden photos (`20261228140000`, `HIDDEN_PHOTOS.md`).
- An email address no longer becomes the profile name (`20261228141000`, also clears existing ones).
- One version number in the app, the file and the release (`scripts/ci/app-version.sh`).
- Tests run on Postgres 17 like production; `config.toml` matches production Auth. The deploy CLI is still 2.1.4.
- Docker images pinned by digest (enforced in CI). OSV and Semgrep run in the Security workflow; real findings fixed
  (database certificate check, zod 4.6.7, Dependabot cooldown), exceptions in `osv-scanner.toml` have a reason and an end date.
- Two overflows with large text: the hike link in «Безпека» and the wave alerts card. The second was hidden because the
  gallery kept push state between tests; it now has its own screen in the stress test, which fails on the old card.
- Dependabot: 11 obsolete PRs closed, supabase-js and flutter_lints updated here, big upgrades left until after release.

Local, Postgres 17.11: SQL 50/50 on a clean reset, Deno 657/657, smoke 79/79 (45/45 operations), Flutter 1040/1040,
analyze clean, `scripts/ci` 132/132. Second pass on the same database (rights, foreign objects, SOS, photos, rewards and
limits under parallel requests): the email name was the only new finding.

AI model build with pinned Python versions (run 52316680268, no publish): benchmark equals the current model (int8 top-1
80%, top-3 93%, 135 photos) and it starts on onnxruntime 1.15.1. Not done: a photo-by-photo comparison, the artifact host
is blocked in this session.

Migration order: all six are older than `20261228142340` from PR #367, so this branch has to be merged first, otherwise the
deploy history guard stops. Both branches together: clean reset with 117 migrations, SQL 51/51.

CI on PR #368: one of the two APK builds failed with HTTP 429 from Maven Central. The Gradle cache key ignored
`pubspec.lock`, so libraries of plugins added after the cache was saved (`tink-android`) were downloaded on every build.
The lock file is now part of the key; the first build with the new key downloads everything once.

Next run: port 54322 was busy again although it is reserved. The reservation only stops new connections; one opened before
that step keeps the port (reproduced in a separate network namespace). Both workflows now move the Supabase ports to 2432x,
below the ephemeral range, and check that all five changed. The stack starts on them locally.

Review of the whole diff after the owner asked whether every task was checked. Found and fixed before the merge:
- SOS no longer closes by itself, so a phone that lost the hike (reinstall, new phone) could not start a new one and had no
  button to close the old. The hike card now shows an open server hike this phone does not lead, with «Я вдома».
- The name clean-up missed an old address after an email change; it now clears any name with «@».
- Revoking a reward with no ledger rows failed instead of taking nothing (`least()` ignores NULL).
Both SQL checks fail on the previous functions. Local: 116 migrations on Postgres 17.11, SQL 50/50, Deno 657/657, Flutter full
suite and analyze clean, API smoke 79/79. The lost-SOS path was replayed against the real handler and database.

Second reading, this time of the merged batches #362–#365 (72 app and server files, 13 migrations, CI). Found and fixed here:
- **The mushroom check was off on phones.** The manifest saved after the download had no model name, so the trained gate did
  not fit and the app fell back to comparing with «не гриб» texts. The name is saved now, and phones that already have the
  model are recognised by the encoder's SHA-256. The unit tests had built the manifest by hand and never saved it.
- Recognition runs one photo at a time (the runtime hands one answer to every waiting call), and an updated or deleted model
  is released only after the photos in progress.
- «Знайшли?» was never asked because of a Guardian hike: the server looked for the track, which «Я вдома» deletes. It now
  uses the route. The old SQL test added points to a closed hike, so it passed.
- A track batch that arrived together with «Я вдома» stayed on the server. Points of a closed hike are now refused under a row
  lock; leftovers of closed hikes are removed by the migration.
- One failing or hanging event in `v1-guardian-tick` no longer loses «Все добре?» for other hikers.
- An empty weather value is no longer read as 0 °C without rain.
- A public pick that was hidden and published again keeps its shown place (`pick_shifts`, server only).
- SOS light: leaving while the camera was opening left the torch on; the camera is released now, the screen stays awake in SOS.
- Deleting the account also stops the push token listener.

Migration `20261228142000`, still older than `20261228142340` from PR #367. Each SQL and app test fails on the old code. Local:
clean reset with 117 migrations, SQL 50/50, Deno 660/660, smoke 79/79, Flutter 1048/1048, analyze clean, `scripts/ci` 132/132.
Not verified: camera, torch and the real model on a phone (`PHONE_CHECKS.md`).

## 2026-12-28 — B6.3, stage 1: server-authoritative Pro (Codex)

Base: `f46180e54232d9b013a5471a05b681d0004701a7`, branch `codex/pro-stage-1-server-entitlements`.
Added the server-only entitlement and billing event tables, the single DB feature function, additive profile fields and
existing analysis/forecast/wave, Guardian, region and private-pick gates. Existing free limits and public-point rules
stay unchanged; the rating master is an independent source. Existing data is retained at expiry. No RevenueCat
credentials, webhook, checkout, SDK or purchase activation in this stage. `docs/PRO_SETUP.md` is preparatory only.

Evidence (local, synthetic, no production access):
- Supabase CLI 2.1.4: `supabase migration new pro_entitlements`, timestamp later than all baseline migrations.
- PostgreSQL 17.12 + PostGIS 3.5.2, repository local bootstrap, isolated single-user backend (regular socket start
  unavailable): all 111 migrations applied. New `pro_entitlements.sql` failed before the migration (missing feature
  function) and passed after upgrade from the 110-migration baseline. Full standalone SQL pass: 41/50, 9 RLS-role
  tests fail identically on original main due to the single-user environment; no claim of real role enforcement
  until normal PostgreSQL CI. Repeated final entitlement regression passed including independent sources, expiry,
  quota, region, Guardian and account export/delete. Existing test expectations not skipped or weakened.
- Deno 2.5.6: ordinary frozen network dependency resolution unavailable. Downloaded official JSR source versions
  matching the lock, checked source checksums against manifests, used exact npm package versions and a temporary
  import map (not committed). `deno test --no-lock --node-modules-dir=manual --import-map=<temporary> --no-check -A
  supabase/tests/v1/{me,analysis,guardian,forecast,wave-alerts}.test.ts`: 140/140 passed.
- `deno check --no-lock --node-modules-dir=manual --import-map=<temporary types> supabase/functions/_shared/v1/{pro,me,guardian,analysis}.ts scripts/ci/integration/v1-smoke.ts`: passed.
- `git diff --check`: passed. New real-handler smoke cases for own/foreign/guest/expired access, plus concurrent
  private-pick capacity at both limits, await GitHub Integration CI. No local Supabase HTTP stack or physical phone.
- Next: review CI results, then stage 2 only after previous CI green. Sales stay disabled.

### Stage 1 CI follow-up

PR #367 first run: Security, real-handler Integration and fresh-database migrations passed. The Tests workflow
stopped at the Flutter/OpenAPI model contract: the existing Me DTO did not parse the two new required fields.
Added additive parsing with safe defaults for old API/cache responses (no local authorization) and Flutter model
regressions. Reproduced exact failure locally before change; `node scripts/ci/check-flutter-openapi-models.mjs`
now passes for all 18 models; `node --test scripts/ci/check-flutter-openapi-models.test.mjs` passes 5/5.
Flutter regression execution awaits CI; no Flutter SDK is installed in the local scratch environment.

PR #367 second run: Flutter, migrations, Android APK, Integration and Security green; three referral tests failed in
Deno because their older fixtures did not provide the new entitlement RPC. Adjusted the fixture to explicitly
represent Free, moved request validation before the entitlement query, and added a test that an unavailable
entitlement check neither masks malformed input nor mutates valid profile state. The complete Deno suite
(`TZ=UTC deno test --no-lock --node-modules-dir=manual --import-map=<temporary exact-version map> --no-check -A
supabase/tests/ supabase/functions/_shared/`) passed 683/683 locally. The first local run in EET had one
unrelated existing EXIF timezone-sensitive test failure; matching CI's UTC resolves it. Re-run standard CI.

## 2026-12-28 — B6.3 stage 2: RevenueCat server, stage-dependent PR

Stage 1 PR #367: exact head c90335e, four workflows green. Owner requested no merging until all stages are complete.
Stage 2 is prepared on a separate dependent branch; live sales remain off. RevenueCat v2 read-only subscription
API is the authority, with explicit product/entitlement, original/current profile, store/environment and confirmed
expiry checks. Webhook uses exact Authorization plus raw-body HMAC, durable event dispatch and per-profile lease.
Server billing status/sync routes use JWT, rate limits, and no client purchase fields. Cron reconciliation uses
server authentication, aggregate health metrics and the DB clock. No actual subscription or production configuration.

Local evidence: 13/13 focused Deno tests using temporary exact-version import map; Deno check of new entrypoints
and tests plus integration smoke typecheck passed. PGlite 0.3.14 minimal PostgreSQL schema migration + SQL test passed
(not a full Supabase/PostGIS run). Added integration checks for disabled sales, guest refusal and independent support.
Workflow permissions passed. No tests disabled. Full frozen GitHub CI and actual Supabase stack remain required;
physical purchases and provider grace-period behavior require separate isolated store acceptance.

## 2026-12-28 — B6.3 stage 3: Flutter purchase path

Base #369 (ca1ca28), all 3 CI green. Stage 3 separate dependent draft; no merge or deployment. Verified
purchases_flutter 12.6.1 official pub.dev archive SHA-256 and exact SDK source; Flutter 3.47.9/Dart 3.13.7.
Maven official package metadata: hybrid common 22.2.1 → native SDK 11.10.1 → Billing Client 9.1.0;
actual Android artifact verification remains required. Native source confirms close disconnects and
clears shared singleton; Blockstore only stores/aliases anonymous user IDs. App uses registered UUID, no logout
call, closes when unregistered after the operation settles, manual-only identifier collection, no attributes.
Android minSdk 24 and singleTop already in place; RevenueCat prefs excluded in legacy/cloud/device transfer,
AD_ID removed. Store build configuration requires public goog_ key + HTTPS terms/privacy; test APK is unconfigured
and store disabled. Artifact scan checks key-shaped material and Billing metadata before upload.

Paywall uses the server profile/benefits. Store base-plan price and period are drawn from the SDK;
purchase locks to initiating logical session, persists a per-account pending marker before SDK call,
does not apply SDK CustomerInfo as rights, confirms from v1-billing/sync only. Session changes, failures,
duplicate presses, restore/no purchase, disabled sales, guest and prior paid access get explicit tests.
Appwide Pro route handles locks and server 403 scoped to originating session; premature region promise removed.
After server confirmation invalidate profile/analysis/forecast/points/Guardian; pending polling on resume and startup.

Local commands/evidence: downloaded official Flutter release archive with verified hash, used official locked
pub.dev archives verified SHA-256, flutter pub get --offline, flutter analyze --no-pub (clean);
first full UTC Flutter run found four expected UI regressions from old toast/region-promise assumptions.
Tests now assert the actual route and unadvertised future feature; full re-run 1052/1052 and latest
focused billing/API/UI run 34/34. Python backup and billing-bundle fixtures plus workflow checks passed.
Independent code/test audit of authority boundary: no client grant, no duplicate purchase while pending, wrong
account cannot apply old result, expiry/revocation server-owned; no live payment or handset QA verified. Real
Google Play sandbox, process kill, asynchronous pending cancellation, account switching while pending,
restore across devices, grace/hold/refund/renewal, actual signed AAB and accessibility TalkBack remain release gates.

### Stage 3 Android CI follow-up

PR #370 Tests, Security, Integration passed. Android built the release test APK but the key-shaped
artifact scanner failed. Reproduced against the checksum-verified Flutter 3.47.9 official Android
release engine: all three ABIs contain the public SkSL builtin shader declaration
`layout(builtin=29)in uint sk_LocalInvocationIndex;`. Old scanner rejects the official engine archive;
new scanner admits only that exact declaration in libflutter.so and still rejects every other
candidate, including a second candidate in the same library. Red/green regression fixtures and the
three actual engine archives passed locally, rerunning full Android CI. No APK was published.

### 2026-12-28 — Pro stage 4: two regions
- Base: stage 3 PR #370, 4/4 CI green. No merges, no production, sales remain off.
- Additive migration: `20261228183319_pro_second_region.sql`. One extra selection, service-only
  RPCs, fresh database-clock access, same quota across regions, no deletion on expiry; existing
  location/privacy and quota RPCs remain the underlying implementation.
- Edge APIs accept an optional authorized region for maps/forests/cards/reports; coordinate-based
  actions resolve the region on the server. DB guarded entry points recheck before writes.
- Flutter: account-scoped map selection, separate region-scoped caches, retained offline files for
  both choices, expiry fallback to main region, retained analysis history. Settings count both region maps
  and trail files and allow deletion even after expiry. No payment configuration.
- Tests: official Flutter 3.47.9/Dart 3.13.7 archive and locked dependency hashes verified;
  `dart pub get --offline`, `dart analyze` (clean), `TZ=UTC flutter --no-version-check test --no-pub --reporter expanded`
  **1057/1057**. `TZ=UTC deno test` with exact pinned npm and checksum-verified JSR source via temporary
  import map: **688/688** in the test directory; including shared billing tests: **701/701**, targeted `deno check` passed. The ordinary JSR resolver was unavailable
  locally; CI still uses the unchanged frozen lock. Flutter/OpenAPI check: 18 models, 5/5 regression tests.
- New SQL and real Edge smoke cases cover selection, guest/Free, expiry, retention, maps and shared
  area slots. Real PostGIS/Supabase SQL and Android APK are pending GitHub CI; physical phone/offline
  map sizes, purchases, refund/renewal and staging remain separate release gates.
- Claude #368 remains unmerged. Local merge-tree preview against 0a00bea: only the progress-log
  append conflict; code auto-merges. Full composite CI remains a final release gate.
- Follow-up before release: both maps and trail packs show storage usage and can be removed separately
  in Settings, including retained packs after expiry. Analyzer clean; profile/gallery stress **194/194**,
  focused expiry/retention widget regression **1/1**. Full CI reruns on the updated head.

### 2026-12-28 — Pro stage 5a: profile badge
- Stage 4 PR #371 at 176785d: all four GitHub checks passed.
- Added `badge_premium` to existing server authority with new migration
  `20261228193506_pro_profile_badge.sql`; same paid/support/Master/guest/expiry rules,
  no new grant source or sales setting. Billing benefit is advertised only with implemented UI.
- Golden PRO marker on profile avatar uses fresh profile `is_pro` and `features`.
  Cached profile is tagged locally and never constitutes fresh badge confirmation. The badge
  disappears on server-confirmed expiry/refund refresh; no device clock or SDK can issue rights.
- Verification: official Flutter 3.47.9 and exact app/tools package SHA256s checked;
  `dart pub get --offline`, `dart analyze` clean; `TZ=UTC flutter --no-version-check test --no-pub
  --reporter expanded`: **1061/1061**; focused profile/cache 14/14. Small screen 320×640
  with 2× text scaling, active→expired and cached UI covered.
- `deno test` with exact-version local npm import map, billing fixtures **14/14**;
  targeted `deno check` passed. PGlite isolated schema fixture verifies migration, Free/active/guest/
  Master/refund/expiry and RPC privileges. Real Supabase/PostGIS and Android APK are CI gates.
  Flutter/OpenAPI 18 models and script 5/5. No real purchase, production change or merge.

### 2026-12-28 — Pro stage 5b: compare analysis areas
- Stage 5a PR #372 at 369c583: all 4 GitHub checks green, after retry of Android Maven 429.
- Additive migration `20261228203600_pro_area_compare.sql`: feature `compare_areas`;
  service-only short-lived comparison reservation, per-user lock, first/last rights and area ownership
  checks, all selected slot debits in one transaction, idempotent replay and lease-bound refund.
  Existing slot quotas shared across regions. Deleted accounts cascade; completed comparison result
  included in own data export; old records cleaned up. No sales configuration modified.
- POST /v1-analysis/compare: bounded body, 2–3 distinct saved areas, server-side horizon and ranking
  with existing forecast engine, no internal numeric score in result; no result claimed if rights
  or calculation fail. Optional forest hints follow existing analysis contract.
- Flutter: one compare screen, server dates, selection of 2–3 areas, honest debit notice, server order,
  same request ID on retry, account/session switch isolation, usage refresh; Free opens Pro.
- Verification: locked Flutter SDK and pub archive hashes verified, dart analyze clean,
  focused Flutter widget/repository **19/19** (including two new widgets); full Flutter suite **1062/1062** before addition of those widget tests, then both passed in focused run.
  TZ=UTC exact-version Deno test suite with temporary checksum-verified local import map **709/709**,
  type checks of v1-analysis and integration smoke passed. PGlite isolated migration fixture:
  free/guest/foreign denial, atomic cap, replay, revoked-before-commit, exactly-once refund, grants passed.
  OpenAPI contract 18 models and 5/5. Actual full role/RLS/PostGIS and concurrent HTTP tests in CI,
  including simultaneous final quota, direct API reject, retry and expiry. Device tests pending.
- Owner handoff before final integration: separate billing-capable staging artifact and staging-only
  tester purchase gate (no production sales/keys); official Google license-test and signed track evidence
  separate. #368 at 0a00bea contains seven migrations all before the stage 1 migration.

### 2026-12-28 — Pro stage 5c: extended weather and analysis maps
- PR #378 at 871e5a3: all 4 CI green. New migration `20261228210400_pro_weather_maps.sql`; benefit `weather_maps`.
- One batched HTTP Forecast API request for 3×3/5×5 points on a cache miss, zero on cache hit, bounded timeout, no extra provider retries or per-cell fanout. The engine receives the same center series for every forest type and date (including comparison); existing Free flow unchanged. For Pro grid, elevation from response and SoilGrids texture preserve terrain input without a second Open-Meteo call. Separate ensemble request omitted to honor one-call rule; still label days 4–7 approximate, never label spatial variation as an ensemble. Source: [official Forecast API](https://open-meteo.com/en/docs), multi-coordinate list, past_days, elevation and weather fields.
- Server-only grid cache: 3-hour Kyiv-day TTL, cleanup after 48 hours, fresh ordinary point-cache fallback on provider failure, never another provider request. No new paid details in directly readable `analysis_areas.last_result`; authenticated GET uses current entitlement + stored owner/region at start and just before response, no-store.
- 30 past complete model days, rain, soil moisture/temp, GDD (5°C base), pressure trend and days after rain; 3 GeoJSON layers, server labels/colors/legend. Missing fields stay unknown; forest layer shows only available database type/age, no invented forest details. No mushroom probability numbers.
- Flutter: weather/compare actions share one existing header row (map stays above navigation); separate session-bound screen, grid/legend/temperature/rain chart + daily readings; no local persistent Pro-data cache. Small/large-text and session checks, existing layout regression corrected and re-run.
- Optional `OPEN_METEO_API_KEY` uses fixed commercial endpoint only; no client key, log or redirect leakage. Existing deploy workflow passes only nonempty secret; no production changes. Commercial provider budget remains BLK-009: [official pricing](https://open-meteo.com/en/pricing) distinguishes one HTTP request from billable volume determined by locations, variables and duration. New local tests use synthetic provider fixtures; real provider/staging commercial performance and cost remain unverified. No purchase.
- Verification: local PGlite fixture (PostGIS geometry functions stubbed) validates SQL compilation, grid sizes, region separation, foreign/Free/refund/privileges; real PostGIS and HTTP integration still required in CI. Deno with exact checksum-verified dependencies (TZ=UTC) and targeted type checks; Flutter official SDK and locked app/tool package hashes verified. Run details in QUALITY_REPORT.
- Exact local checks: `dart analyze` clean; `TZ=UTC flutter --no-version-check test --no-pub --reporter expanded` final **1066/1066** after fixing two initial regressions (test scroll and header layout). Focused 8/8. `TZ=UTC deno test` exact-version checksum-verified local import map **718/718**; targeted `deno check` v1-analysis, weather-grid, engine tests, smoke passed. OpenAPI 18/5. Normal GitHub CI keeps pinned dependencies/lock unchanged.

### 2026-12-28 — Pro stage 5d: GPX and 30-day hike archive
- PR #379 at cbf6427: all 5 CI green, including Season replay. Additive migration
  `20261228213400_pro_hike_archive.sql`, feature `gpx_tracks`.
- At hike close, existing live points move transactionally into a separate service-only archive,
  preserving existing distance/trophy summaries, clearing last location, and never consulting billing
  on the safety path. If the move fails, close still succeeds and points stay private for recovery.
  Closed live data cannot be read through the old endpoint or client RLS; a late packet cannot
  repopulate closed location. In-flight Guardian reads recheck the current hike/authorization.
- Owner list is keyset-paginated, days since close by DB clock, GPX 1.1 generated server-side only
  for own completed hike with current Pro. No public URL/storage, no names or account data in GPX;
  inaccurate GPS omitted and gaps split. No silent truncation (20,000-point bound).
- Exact logical access windows: Pro 720h, Free 24h; bounded cleanup every 5 min, user-lock recheck
  before entitlement-dependent deletion. Legal own-account export includes only retained own points;
  delete account cascades. Hike summaries and trophy stats remain. Open SOS/Guardian track untouched.
- Flutter archive entry in Safety and session-bound screen; explicit GPS privacy warning, Android
  ACTION_CREATE_DOCUMENT writes only to user-selected file (no broad storage permission or private
  persistent GPX cache). Cancellation/failure and session change handled; native file-picker acceptance
  on phone is still required. GPX schema validated against [official GPX 1.1 XSD](https://www.topografix.com/GPX/1/1/).
- Parallel #368 applies older late-track migration; this stage keeps the same guards and route-fallback
  feedback fixture (identical test file), additionally uses own recent archive points for feedback.
  Does not change #368 branch. Full composite CI remains required.
- Exact local tests: Flutter official SDK/dependency SHA verified, analyzer clean (removed redundant
  import), full `TZ=UTC flutter --no-version-check test --no-pub --reporter expanded` **1069/1069**,
  focused GPX 3/3; Deno full exact-version/JSR checksum fixture **724/724**, targeted type checks
  guardian, archive tests, smoke passed. PGlite local SQL fixture actual move/recovery, access,
  windows and SOS passed; full PostGIS/export/RLS/real HTTP integration and native APK are CI gates.
  OpenAPI 18 models, 5/5. No production, billing changes, merge or real live SOS.

### 2026-12-28 — Pro stage 5e: boundary-only Ukraine overview

- Added `20261228223400_pro_ukraine_overview.sql` (append-only) and the server feature
  `map_all_ukraine`. Mixed-auth `v1-regions` retains public single-region geometry;
  national GET requires a registered JWT and current database rights before data is returned.
- PostGIS topology-preserving simplification of all 27 units at bounded server-selected
  tolerances; cache ceiling 290 KB in DB, wire ceiling 300 KB, no dropped units.
  Cache is service-only, invalidated on source changes. The aggregate contains only
  bbox, IDs, slugs, names, geometry and attribution; no forests, finds, forecasts, signed
  URLs or user data. It does not expand accessible-region permissions.
- Flutter replaces the region screen (does not mount hidden working map layers), uses an
  in-memory, session-bound overview, pan/zoom, accessible list and return to chosen
  region. Server-based fresh rights hide the view after downgrade; no offline copy.
- Checks: `dart analyze`; `flutter test --no-pub --reporter expanded`; focused overview
  3/3; full Flutter 1072/1072; Deno full 726/726, full type check; OpenAPI contract 18 models and script 5/5;
  Edge auth matrix 20 endpoints. PGlite fixture used stub geometry for cache, grant and
  invalidation behavior; actual PostGIS/seed size, RLS, HTTP and APK await GitHub CI.
- Added actual-local-Supabase SQL and integration tests covering grant, guest/Free/refund,
  cached denial, 27 boundaries and size, and no access widening to other areas. Physical
  Android accessibility and real device view only after isolated staging. Sales stay off.

### 2026-12-29 — Pro stage 6: group trips plan only

- Stage 5e exact head e7331c9: Tests, Security, real v1 Integration, Android APK all green.
- Reviewed ADR-017 §17.1–17.7, later ADR-021/022, B8.1–B8.6, actual regional PMTiles,
  friends, private-point and Guardian code. Added `docs/PRO_GROUP_TRIPS_PLAN.md`:
  six incremental PRs, server auth, member invitations without URLs, offline/conflict,
  private shares, retention/expiry, independent safety, acceptance and 29–47
  person-day working estimate. Updated B8.2 to newer in-app friends decision.
- Stage 6 intentionally documentation only: no `group_trips` entitlement, tables,
  API, sales or production change. Owner decisions remain prior to implementation.
  Next: isolated staged billing acceptance path and exact combined CI with current
  Claude changes. Do not merge any PR or deploy.
- Commands: `git diff --check`; verify relative plan link and feature not added.

### 2026-12-29 — isolated billing acceptance candidate

- #382 exact 15cac57: Tests, Integration, Security green; docs-only stage 6, no group
  trips feature or implementation. #381 Android green.
- Append-only `20261228233400_pro_staging_billing.sql`: sandbox_sales_enabled defaults
  false; only registered owner-managed tester, separate project-bound Edge marker,
  nonempty RevenueCat config/secrets, and normal sales false can buy in staging.
  Internal settings remain server-only; scope is not an entitlement source.
- Explicit staging sync queries only sandbox, rejects production snapshots, filters
  event targets, ignores authenticated production event signal in staging. Revoked
  tester cannot sync or start native store. Existing production sales/rights unchanged.
- Native store checks mutually exclusive build flags and exact staging backend; client
  requires matching server test mode/test allowance for offer, buy, restore and
  confirmation. Normal test APK stays unconfigured; production AAB workflow unchanged.
  Owner-run `scripts/ci/build-staging-billing.py` validates separate project refs/IDs,
  public defines, signing mode and Firebase package, scans artifact; no publication.
- Official Google Play and RevenueCat sandbox docs linked in PRO_SETUP §9. License
  tester sideload and signed closed track are distinct acceptance evidence;
  real provider, device purchases and staging deployment remain owner-controlled.
- Local: Deno 20/20 billing tests + targeted typecheck using exact lock-verified npm
  dependencies (direct Deno resolver network reset; manual local cache, CI lock unchanged).
  PGlite minimal SQL fixture tested gate, revocation and grants; Python 10/10 combined
  bundle/build validation; OpenAPI 18 models/5 script tests; Edge auth matrix 20.
- No production, purchases, products, secrets or deploy performed. Full actual DB/HTTP,
  Android CI and final combined candidate still required.
- Final Dart analyzer clean, focused billing/paywall 15/15, complete Flutter **1074/1074**
  after returning an explicit unavailable result on build/server-mode mismatch
  (initial focused regression was corrected; full rerun on final code).
  Verified 260 hosted dependency archives against SDK/app lock SHA256, Flutter 3.47.9
  official SDK SHA256. `dart analyze`; `flutter test --no-pub --reporter expanded`.

### 2026-12-29 — combined Pro / parallel audit validation

- #383 exact d4c5948: Tests, Security, real Integration, Android APK all green.
- Combined validation branch (not main/deploy) combines exact #383 parent with
  Claude #368 0a00bea1; main f46180e is ancestor of both. Only append conflict in
  PROGRESS.md, preserved both complete append blocks. New merged blobs and
  Claude existing blobs will be verified against local git tree.
- 16 new ordered, unique migration versions, no edits to old migrations.
  Reviewed overlapping hike guards/feedback: later Pro archive retains Claude
  late point guard/route fallback. Actual real migrated PostgreSQL + edge
  HTTP, Flutter/Android and expanded security checks required on exact tree.
- Local commands: git merge-tree, git diff --cached --check, migration version
  uniqueness; OpenAPI 18 models, Edge matrix 20 functions, Android signing,
  Python bundle/build 10/10 and backup 2/2, Deno lock fixture 2/2, workflow/
  API/signing/auth Node script tests 108/108, workflow permissions 18 explicit.
- Added `docs/PRO_RELEASE_GATE.md`: exact branches, previous CI, owner staging,
  physical device, provider/legal/deployment, controlled merge order; NO-GO
  for production and sales off. No merge of any PR, deploy, purchase or secret.

### 2026-12-29 — combined CI remediation

- First #384 exact e022928: 4/6 workflow conclusions green (real Integration
  on migrated PostgreSQL 17, Android, forest type, Season replay). Tests unit
  Deno/migrations/dependency jobs green, Flutter analyzer failed at 95 new
  flutter_lints 6 diagnostics; Security Gitleaks/Semgrep green, OSV failed on
  one transitive node-forge version (7 advisories, including 2 high).
- Local `dart fix --dry-run` and `dart fix --apply --code=unnecessary_underscores,use_null_aware_elements`:
  95 fixes across 41 files, reviewed exact diff (unused wildcard parameters and
  equivalent omission of null collection entries only). No lint rules, test
  expectations, or security scanners disabled. Analyzer: no issues.
- Root Deno lock node-forge 1.4.5→1.6.0, compatible with Firebase Admin 12.7.0
  manifest range ^1.3.1. Downloaded npm exact tarball, verified SHA512 integrity
  from registry metadata, standalone npm audit zero; local installed SDK
  dedupes to 1.6.0 and initializes synthetic certificate + messaging without
  contacting Google/push. Regression in OSV lock input checks patched version.
  Direct local frozen Deno cache network reset; full frozen Deno + OSV CI required
  on corrected head. Production's transitive resolution remains staging/owner
  acceptance (repo lock alone is not proof of a deployed runtime).
- Local Node checks 111/111; OpenAPI 18 models, auth matrix 20, workflow
  permissions 18; Python billing bundle/build 10/10. No changes to migrations,
  billing settings, product, production, or branch #368.
- Direct OSV package query (public metadata, 2026-12-29) returned zero
  advisories for node-forge 1.6.0. Existing documented scanner exceptions remain
  unchanged; the uuid advisory is rated moderate. No claim about external
  deployment or unscanned code.
- Final local corrected full Flutter suite **1085/1085**, Dart analyzer clean;
  exact Flutter SDK archive SHA256, 260 hosted archives SHA256 verified from
  SDK/app locks. Full CI including Security must rerun on corrected exact head.

## 2026-12-29 — Pro post-review (combined draft #384)
- Scope: eight independent review requirements in PRO_RELEASE_GATE.md; no merge,
  deploy, production requests, actual purchases or sales activation.
- First red evidence: isolated draft #386 SQL 52532618462; #387 Flutter
  52532757663; #388 Deno and SQL 52532774961; #389 local Deno targeted
  regressions; local baseline Flutter 42 passed / 6 failed. Documentation
  retention check 2 red on original text. Stable paid watcher actual baseline
  10 reads in five minutes vs 1 in corrected watcher.
- Add-only SQL migrations 20261229133500 and 20261229133600; archive ownership
  and API access remain separate from retention. Keep the prior main unchanged.
- Commands: pinned Flutter 3.47.9 `dart analyze` (clean), `flutter test --no-pub`
  targeted billing/navigation/guardian/forecast (56/56); watcher + clock guards
  (5/5), Deno 2.9.10 targeted billing/weather-grid/analysis with local package
  cache and strict typecheck (91/91), Node governance (82/82 and 18 workflow
  checks), docs-only Node retention (2/2).
- Full exact GitHub CI on updated #384 required, including real database
  SQL/RLS, HTTP integration, Android APK build, security and replay.
- Sandbox actual responses unavailable: PRO_SETUP §9.4 acceptance matrix
  records UNVERIFIED (not inferred from mocks), separate owner staging setup.
- #385 is a separate dependent photo fix verified on previous #384; revalidate
  with new candidate before release. No merge authority.

## 2026-12-30 — all of Pro in one PR
- #368 merged and deployed (7 migrations, all functions). On `main` the Security workflow turned red afterwards: new
  advisories for `node-forge` 1.4.5 (transitive, `firebase-admin`); the Pro lockfile already has 1.6.0.
- Merged #384 into a branch from the current `main`, no conflicts. #386–#389 are fully contained (only formatting differs).
- Re-read the post-review commit `d0c1c9b` and re-ran the independent scenarios: archive survives a late renewal, is
  removed 7 days after Pro ends and after 24 h without Pro history; a pending purchase after a refund grants nothing.
- Local: 128 migrations on an empty database, SQL 58/58, Deno 722/722, script tests 135/135, Flutter 1102/1102, analyzer clean.
- Not verified: real store payments, a physical phone, staging.

## 2026-12-29 — ADR-019, економія приватних фото (після #384)
- Base `ae4b977b7ec0ceb965cc8330733c2794c6d136ea`, окрема гілка для draft PR.
  Ніяких production reads/writes, merge/deploy, старі фото/міграції не змінювалися.
- New APK: durable account-local original before upload; server checks original EXIF,
  strips metadata, converts private photo to bounded JPEG ≤30 KiB/480 px.
  Retry/failed conversion never saves the full upload as fallback. Old APK without
  local-retention capability keeps prior full-photo behavior until approved rollout;
  public creation unchanged. Cleanup recognizes private thumbnail suffix; signed URLs
  remain private/no-store. Existing privacy, account deletion and point quotas unchanged.
- Original moves from draft to app-private owner directory on success, separate from
  drafts, not backed up; on point deletion and account wipe local copy is removed.
  Failed local move keeps draft; explicit warning on publication of preview-only point.
- Pinned exact `@imagemagick/magick-wasm@0.0.47` (SHA512 in lock), restricted raster
  coders and resource limits. OSV npm query no advisories; upstream C library version
  separately reviewed and staging/packaging/coder availability acceptance required.
- Local Deno 2.9.10 exact-code targeted suite: 106/106 before final additional card
  test, strict check v1-picks, photo-cleanup, integration script passed using
  manual local npm package cache / SHA-verified JSR sources (not frozen CI).
  Synthetic high-entropy RGB PNG 3,001,983 B → 23,727 B; all JPEG/PNG/WebP codecs
  exercised; restriction and malformed-image regression. Flutter SDK archive + 260
  packages SHA256 verified; analyzer clean; focused suite 48/48 before two additional
  tests. Full frozen Deno/SQL/HTTP/Android/Security/Flutter CI still required.
- Added [capacity plan](../PRO_CAPACITY_PLAN.md) with separate prioritized weather,
  notifications, tracking, map, cleanup, monitoring and billing capacity tasks.
  No changes to SOS/Guardian cadence, weather engine, storage deletion policy, Pro.

## 2026-12-30 — Android 16 KiB native compatibility follow-up
- Separate child of green #384; no change to #384 or model pack. Verified old
  CI APK 18149864097 fails native check; 1.23.2 official AAR 64-bit LOADs
  aligned, SHA pinned, old FFI preserved, no Java SDK/telemetry startup.
- Local published BioCLIP encoder comparison 1.15.1 vs 1.23.2: 11/11
  vectors bit-identical; new CI APK/AAB/zipalign gates and prior signing
  separation maintained. Details in [ANDROID_NATIVE_RUNTIME.md](../ANDROID_NATIVE_RUNTIME.md).

- First candidate `8a9bdf7`: Flutter, SQL, Security and Integration passed; APK/AAB failed because AGP 9.1 rejects Provider in legacy SourceSet API, Tests guard expected 18 rather than 19 workflows. Replaced SourceSet path with annotated per-variant generated JNI task, extended isolation guard and mutation test for new read-only PR AAB check. Full CI rerun required.

- Candidate `ff37d7c`: real APK and isolated AAB both built; each contained 16/16 aligned 64-bit libraries, including ONNX Runtime for arm64 and x86_64. Bundle-generated APK passed the native gate and SDK zipalign. Security and Integration passed. Tests failed on the new isolation mutation (the first filename occurrence was a path filter rather than the command). Hardened command matching and job permission/environment/checkout isolation; 10 labeled mutations rejected, including four previously accepted cases. Full CI rerun required.

## 2026-12-31 — #385 and #392 reviewed and combined on top of `main`
- #393 (all of Pro) merged and deployed: 11 migrations, 20 functions, every workflow on `main` green.
- #385, found and fixed: when the phone could not store the original, a private find could not be saved at all. It is now
  saved with the full photo on the server, as before, and the person is told. Regression test failed first.
- #385, production packaging: `v1-picks` bundled with the deploy's own edge runtime (1.65.6) grows from 1.0 to 11.1 MB
  compressed (limit 20 MB). Under the 2 s CPU / 256 MB limits a 1600 px photo takes 0.2-0.5 s in a new worker and
  0.12 s in a warm one; a cold start of the function is about 20 ms slower. Local container, not production.
- #392: library hash, alignment and `minSdk` checked against Maven Central; model output identical on 27/27 inputs.
- Local: Deno 731, Flutter 1107, script tests 136, analyzer clean. Not verified: a physical phone.

## 2026-12-31 — Pro no longer pushes itself on free users (owner decision, ADR-005)
- #394 merged and deployed: 20 functions (`v1-picks` 11.2 MB), all workflows on `main` green.
- Every locked control used to open the full Pro screen. It now shows a short message that closes by itself; the list
  opens only from the profile, the settings or «Докладніше».
- Pro-only buttons are hidden without the server feature on the forecast, map and safety tabs, and appear at once after a
  purchase. Three old tests asserted the pop-up and were changed; the new ones fail on the old screens.
- Local: Flutter 1115, analyzer clean. Client only: no migrations or server functions. Not verified on a phone.
- Same PR, owner's request: the forecast map is always full width. It used to shrink to end above the nav bar, so the Pro
  buttons and a long cold-weather advice cut it to 238 of 355 dp on the owner's phone (reproduced in a test at 411x917).
  `FitAboveBar` removed; the frame is capped at the map size on tablets.
- Same PR: the test APK ships ARM libraries only. Flutter 1116, script tests 136, native-page tests 4.

## 2026-12-31 — public label stays in the forest, wave alerts in batches, photos of deleted finds
- ADR-019 §19.6: the phone sends the forest outline around a public find; the server places the label inside it, 300-500 m
  away, or as far as a small grove allows. Without an outline (old APK, no forest there) the old shift stays. A
  republished find keeps its label; existing labels do not move.
- A simulation of 20-30 finds at one place showed that per-find shifts in a small grove averaged out to the real place.
  Later finds there are now shown beside the author's first label. The simulation is a permanent test.
- Outside a forest and in groves under ~50 m the usual 300-500 m shift stays; the owner confirmed it and ADR-019 §19.1
  and §19.6 were changed (they used to show such finds exactly).
- Wave alerts: a call leases users for about a minute and reports how many remain; the scheduled script repeats until none
  are left. A failed user is retried up to 3 times a day; a wave is marked as sent only after a push was accepted. If one
  of a person's two phones got the alert, it is not repeated.
- Originals of private finds deleted on another phone are removed once per app start, only when the server confirms the
  deletion to the same account.
- Migrations `20261231100000`, `20261231110000`; both keep the old functions for the code running during the deploy.

## 2026-12-31 — PERF full audit (owner request, Codex)

- Base main `6bcf0dca` (#395); compare client with `99bdc848` (70 files).
  Parallel screen review; one branch `codex/perf-full-audit`, no server,
  migration, picks/original-photo, release TODO or dependency changes.
- Confirmed baseline → candidate (synthetic fixtures): 4→1 geometry and
  4→1 forest loads, 3→0 map-region changes (historical 99bdc848: 1/1
  geometry/forests); account/extra-region change and expiry preserved.
  Forecast header and minimap 3→0 rebuilds; identical home-widget writes
  20→5; snapshot signatures unchanged; weekly playback timer suspended
  while invisible. Map area GeoJSON decisions 4→1 and region dialogs 2→1.
- Decorative clock in background 40→0 steps/2s; profile header 3→0,
  window clock 3→0/15min, spores 15→0/1s, cat 6→0/250ms, library book decode
  3/3 unbounded→0/3; repeated cabin action 2→1, catalog map repaint
  decisions 3→0. Recognition preview full-source→frame-sized decoder,
  static image during animation (model/input/warnings unchanged).
- Safety list 3→0; idle hike card 3→0/3min, active timer retained. SOS hold
  duration preserved independent of OS animations; no GPS/Guardian/
  siren-polling changes. Sign-in controls serialize competing taps.
- Added opt-in frame sampler p90/p99 and budget-overrun counts, no
  per-frame notification; actual FPS/dropped compositor frames not
  measured. [Full screen matrix + proof](PERFORMANCE_AUDIT.md) and
  [phone checks](PHONE_CHECKS.md).
- Local exact SDK Flutter 3.47.9 / Dart 3.13.7, SHA-verified offline
  packages; `flutter pub get --offline --enforce-lockfile`, targeted
  fail-first and rerun on identical fixtures (22 intended red→green);
  `flutter analyze --no-pub` no issues. First integrated run 1142/1143;
  library test adjusted to unwrap ResizeImage while retaining original
  asset/seal/lock/ribbon assertions. `flutter test --no-pub --concurrency=2 --reporter expanded`: **1143/1143 passed**, 0 failures
- Only isolated synthetic tests. No merge, production, Play release,
  payment or sales change; physical Android/profile GPU/phone acceptance
  and sandbox remain NO-GO.

- Conflict resolution against main `7cd4ba0` (#396): both progress entries
  and both phone-check additions retained; no product-code conflict.
  Full CI re-run required on the updated PR head.

## 2026-12-31 — «Check notifications» in Settings for every registered user (owner request)

- The self-test alarm (`v1-guardian` `test_alert`, unchanged) was visible only to people who already guard someone.
  Now «Налаштування → Сповіщення й дозволи» shows «Перевірити сповіщення» once notifications are on.
- The app first registers this phone, so «sent» cannot refer only to another device. Client-only change.
- Test APK contains the Firebase configuration since the 15:44 UTC rebuild of 1189; delivery itself is not verified yet.

## 2026-12-31 — push confirmed on a phone; review of the performance PR (#397)

- Owner, build 1193: «Пробна тривога» arrived twice, so server key, APK configuration and phone registration work.
  Friend requests and real Guardian alarms between two phones are still unchecked.
- #397 read in full. Kept: no reload of region data on every profile refresh, paused decorative timers, SOS hold stays 3 s
  with system animations off.
- Two regressions fixed, both with fail-first tests: weekly playback froze on «Пауза» with reduced motion; region border and
  forests that failed offline no longer recovered with the next fresh profile (now retried only while incomplete).
- Flutter 1154 tests, analyzer clean. FPS on a phone is still not measured.

## 2026-12-31 — Forecast tab smoothness

- Weather and sticker animations share one clock (they could request frames out of step before).
- Map frame no longer uses an advanced blend; shadows and wood hidden under opaque content are not drawn
  (`lib/core/hollow_decoration.dart`). Look verified by pixel comparison on Impeller and Skia.
- Flutter 1158 tests, analyzer clean. Relative software measurements only; FPS on a phone is still not measured.
- Left for the owner: nav bar blur (RELEASE_TODO, PHONE_CHECKS 33). Owner decision: the weather mushroom never freezes,
  neither at rest nor while scrolling.

## 2026-12-31 — cross-review follow-up, wave 1: hike safety and privacy

- Findings of the mutual review checked against current `main`; confirmed ones fixed, each with a test.
- Guardian: a start whose reply was lost is persisted with its `client_id`, retried or closed; «All good?» prompts go through
  the durable queue (migration `20261231140000`); replayed GPS packets no longer look fresh (`newest_age_s`, optional).
- Way home uses the trails of the extra region too, also after Pro ends. SOS clears messages that lead elsewhere.
- Notification self-test targets this phone; opt-out made offline reaches the server later.
- Recognition: frames without a mushroom no longer weaken a danger warning; photo check bound to the exact encoder file;
  a damaged model file is replaced; history is not recreated after account deletion.
- Old APKs keep working: every new request field is optional.
- Deno 777, SQL 61 files, Flutter 1180 tests, analyzer clean. Not checked on phones.

## 2026-12-31 — cross-review follow-up, wave 2: data integrity, Pro, CI

- Finds: a lost database reply no longer removes the photo of a saved find; a confirmation that did not get recorded is
  completed on retry; a photo retaken after a lost reply stays a separate draft.
- Forecast: a few hourly values are not treated as a whole day; concurrent new areas charge the slot they really take; a
  saved forecast is never dropped. Region data retried once when the fresh profile arrives mid-download.
- Wave alerts: consent and account re-checked right before sending (migration `20261231150000`).
- Pro: purchase on hold or paused is not hidden by an older finished one; the sync job drains a burst in one run.
- CI: strict action and image pins, public-only store key, legacy privileged tokens in artifacts, real 32-bit ARM check,
  model-training cache bound to the exact encoder file; NULL-safe SQL assertions.
- Hidden animations pause while another screen covers them; the visible mushroom keeps moving (owner decision).
- Deno 787, SQL 61 files, Flutter 1184, CI scripts 142 tests. Not checked: phones, real store purchases.

## 2027-01-01 — deploy uses the same Supabase CLI as the tests (2.122.1)

- #406 deployed (`6c938daa`): both migrations applied, all functions live. The batch run of wave alerts after #396 finished
  with `remaining 0, failed 0, unconfirmed 0`.
- Deploy CLI 2.1.4 → 2.122.1, `major_version = 17` in `config.toml`; the version swap steps are gone from the tests.
- The new CLI prints another migration table, so the history guard reads JSON (`check-migration-history.mjs`) and stops on
  anything it cannot read or on a migration that only the server knows.
- It also keeps the server's login protection unless the value is explicit, and skips functions with unchanged code.
  `verify_jwt` is now written for all 20 functions; the last deploy step compares the server with the auth matrix.
- Functions are bundled in Docker; the deploy stops first if Docker is missing.
- Checked against a local fake of the Supabase API with the real workflow steps: wrong protection is corrected although the
  code did not change; the photo codec works from the new bundle. First real deploy after the merge
  (`36eaef38`) succeeded: 137 migrations read, 20 functions live with the protection from the matrix.

## 2027-01-01 — billing sync and photo cleanup no longer hold the request queue

- pg_net takes no new requests until the previous ones finish, and Guardian is checked every minute through the same queue.
  Both jobs could hold it for up to 50 s. Now they are answered at once and work afterwards, like the wave alerts
  (`_shared/v1/background.ts`, migration `20270101140000`). Without the header both functions answer as before.
- Photo cleanup stops itself after a minute of listing or 100 s in total and still writes its report; before, a run cut off by
  the platform left none. Deletion is still off by default.
- `background_jobs.sql` fails when any scheduled call, except Guardian itself, holds the queue.
- Deno 832, SQL 65 files. Not checked: the real project, a configured store.

## 2027-01-01 — photo cleanup reaches every file

- The cleanup walked the storage folder by folder from the first one and stopped at a limit, so with thousands of users the
  last folders were never looked at. The database now lists only files without a live find (migration `20270102100000`), and
  after the cross-review every run continues from the place where the previous one stopped; after the last file the pass
  starts over. The saved place is the storage id of a file, never a path or a user id.
- The report row exists from the start of a run and is updated with every page, so an interrupted run looks unfinished.
  `stopped_by` says why a run ended. A second run at the same time does nothing.
- One time budget for the whole run: every step is limited to 10 s, no new work after 80 s, the rest is for the report. A file
  whose state could not be checked is neither deleted nor skipped.
- Found on the real local storage: a hundred file paths did not fit into the request address (414), so with about a hundred
  waiting files every run failed. Fixed: 50 per request.
- Unchanged: age limits, state of the find and its owner, the last live-reference check before every deletion, at most 500
  deletions per run, `dry_run` by default.
- Local: 200,000 files listed in 2 s; 355 synthetic files in the real local storage — 352 abandoned ones removed in three
  limited runs, a live photo, a fresh draft and a photo of a recently deleted find kept. Not checked on the hosted server.

## 2027-01-02 — the first morning of the wave schedule

- #411 deployed (`0d581c60`): migration `20270102100000` applied, 20 functions live.
- The backup «Wave alerts» run at 12:15 UTC succeeded but found one user the morning database schedule had not checked; the
  same user had been waiting the day before. Cause not known yet: the agent cannot read the server. The owner gets a
  read-only query, `scripts/dev/cron-check.sql`; the Guardian's minute check uses the same path.
