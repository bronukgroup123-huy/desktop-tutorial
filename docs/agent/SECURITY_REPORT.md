# Security baseline

Date: 2026-11-22 (updated by the second pass)
Scope: repository source, CI configuration and a fresh local database with all migrations. No production
probing or secret inspection was performed. The repository is public: this report names components and
fixes, not exploitation steps.

## Confirmed critical findings

### Internal Guardian processors were callable without service authorization

The deployment disables platform JWT verification for all Edge Functions. Three internal processors created a service-role database client before authenticating the caller. The Telegram test endpoint also accepted any GET. SEC-001 adds a shared exact service-role bearer check, rejects missing configuration, and removes the test endpoint from deployment.

Current state: merged in PR #108; takes effect after deployment. Staging verification pending (no staging project).

### SECURITY DEFINER functions executable by API roles

Verified on a fresh database: the global PUBLIC EXECUTE default left eight SECURITY DEFINER functions
executable by anon and authenticated, including the administrative forest import (no fixed search path) and
four PostGIS lookups that bypass Edge Function rate limits.

Current state: fixed and merged in PR #109 (migration + regression test that fails CI for any future
SECURITY DEFINER function reachable by API roles or without search_path). Staging verification remains
blocked by BLK-007.

## Confirmed high-risk weaknesses

- Legacy Guardian v0, demo, weather proxy and legacy forecast sources were retired in merged PR #111.
  Legacy data tables remain until the owner decides their retention policy (BLK-009).
- IP rate limiting failed open and used a non-atomic fallback. Fixed in merged PR #112: the fallback is
  removed, RPC results are validated, and public reads and mutations return retryable 503 when the counter
  cannot decide. Deployed behavior remains unverified without staging.
- The global `--no-verify-jwt` deployment policy was removed in merged PR #113. A machine-readable matrix
  makes platform JWT verification the default; CI rejects any new or renamed function until it is
  classified. Deployed smoke tests remain pending without staging.
- Full Deno type checking is blocking after merged PR #111.
- Android signing is separated in merged PR #117: the normal workflow produces only
  a clearly labelled test APK and cannot access store secrets; a separate manual AAB workflow requires all
  real signing inputs and has a Gradle fail-closed guard. Owner-authorized real-key validation is pending.

## CI credential scope

CI-001 found no confirmed leak, but production deploy and smoke workflows relied on repository-default
token rights and exposed their secrets to every step in each job. The hardening merged in PR #119 makes both
tokens read-only, moves credentials to exact consumer steps, masks dynamically fetched anon/service-role/JWT
values, and blocks regression across all workflow files. No secret value was inspected or printed.

OPS-001 applies the same boundary to `wave-alerts.yml`: management credentials exist only on the invocation
step, the fetched server key is format-validated and masked before use, and failure logs contain only the
failing stage, HTTP status and an allowlisted snake_case error code. OPS-001b follows Supabase's current key
contract: it prefers the project's `default` secret key and retains a temporary legacy `service_role`
fallback. OPS-001c avoids the gateway's API-key interception by carrying that key only in the handler-only
`x-mr-server-key` handler header. `v1-wave-alerts` independently requires an exact trusted server key before
any database work; missing, malformed, bearer-only and `apikey`-only requests fail closed.

OPS-003 handles the remaining hosted-runtime key-catalog mismatch without weakening that boundary. The runner masks
both validated candidates, tries the new `default` secret first, and may try the single legacy `service_role` key
only after the handler's exact `401 unauthorized` response. It does not retry gateway errors, malformed responses or
other failure codes. The legacy path is migration compatibility and should be removed after production consistently
accepts the new secret and Supabase's legacy-key migration is complete.

OPS-003d (PR #221) removes that key-catalog dependency from the hosted Wave alerts workflow. The job receives only
`id-token: write` and `contents: read`, requests a short-lived token for the exact Edge Function audience, validates
the GitHub token endpoint before sending the request bearer, masks the returned JWT and sends it only in a dedicated
handler header. The function accepts only RS256 tokens signed by GitHub's JWKS with the GitHub issuer, a ten-minute
maximum age and exact repository, immutable repository ID, `main` branch, workflow path, event, GitHub-hosted runner,
commit SHA and workflow SHA claims. A live reference to a different repository, branch or workflow therefore fails
closed. The internal server-key path remains for non-GitHub callers; no production secret was read or changed.

## Edge Function authentication matrix (second pass, 2026-11-22)

| Class | Functions |
|---|---|
| Platform JWT + user/session verification | me, v1-analysis, v1-forecast, v1-forest-zones, v1-friends, v1-guardian, v1-me, v1-picks |
| Platform JWT + exact service-role bearer | v1-guardian-tick |
| Handler-verified server secret (`x-mr-server-key`; gateway JWT bypass) | v1-wave-alerts |
| Public, no bearer required | catalog, regions, v1-air-alerts, v1-app-config, v1-regions |
| Mixed public read + handler auth for mutation | picks |
| Webhook secret (gateway JWT bypass) | v1-telegram-webhook |
| Not deployed / retired | Guardian v0 functions, guardian demo, legacy forecast/weather proxy, guardian-notify-test, test-telegram |

Supabase Anonymous Sign-In produces a valid user JWT, so guest flows continue through `user_jwt` endpoints.
Handler-level `assertRegistered` remains responsible for operations forbidden to guests by ADR-001.

## Database privileges (verified on a fresh database)

- No table or view in `public` is reachable by API roles without RLS; all views use security_invoker.
- After PR #109 no SECURITY DEFINER function is executable by anon/authenticated.
- Two SECURITY INVOKER helpers (get_gdd_state, upsert_gdd_state) remain executable by anon; RLS allows read
  only, writes fail. Low risk; clean up with SEC-005 if unused.

## Rating ledger integrity

PROD-001 introduced an append-only `rating_events` ledger, but its initial trigger did not serialize the
read-sum-write sequence. SEC-007 (PR #130) adds a real two-connection regression and locks the affected
`public.users` row before recomputing the sum. This prevents concurrent trusted server sources from leaving
`users.rating` below the committed ledger total. The trigger remains SECURITY INVOKER, has a fixed empty
`search_path`, and is not executable by `PUBLIC`, `anon` or `authenticated`.

## Production dependency audit

SEC-009 (PR #201, commit `37210c3`) found that `osmtogeojson@3.0.0-beta.5` pinned
`@xmldom/xmldom@0.8.3`, which `npm audit --omit=dev` reported as one critical parser finding plus the
affected parent package. The npm-proposed downgrade was rejected because it uses the obsolete unscoped
`xmldom` package. A narrow override now resolves `@xmldom/xmldom@0.9.12` for Node and current Deno 2.x.
JSON and XML OSM conversion regression tests pass, the forest generator remains 11/11 green, and the
production dependency audit reports zero vulnerabilities. CI now installs with lifecycle scripts disabled,
runs the conversion compatibility tests, and blocks new production dependency advisories.

## Storage cleanup log privacy

SEC-010 (PR #268) found that `v1-picks` best-effort Storage cleanup logged the complete object path and the raw
Storage error. Draft paths contain the authenticated user UUID plus a client UUID; provider errors may repeat those
identifiers. Cleanup failures now emit only a static event name, while the API still succeeds or fails exactly as
before. A regression test supplies an error containing path/user identifiers and proves that none reach the log.

Regression-first evidence: hosted test-only run `49134974201` passed strict type checking but failed the new privacy
test (632 passed, 1 failed). After the fix, run `49135101805` passed the Deno suite, shifted-clock tests, full type
checking, fresh-database SQL/RLS/security tests, Flutter analyze/tests and production dependency audit.

The same audit found no npm advisories and the Edge Function authentication matrix remains complete. GitHub
Dependabot alerts are disabled, while code-scanning and secret-scanning alert APIs are not visible to the current
integration; those are visibility gaps rather than clean security signals.

## Autonomy workflow credential isolation

SEC-011 (PR #270, merged as `c3d13b4`) addresses the separately authorized hardening identified by SEC-010. Previously, the owner-gated
maintenance job inherited both the OpenAI key and a write-capable GitHub token, and checkout persisted that token.
If the paused workflow were ever enabled, an AI-controlled command would therefore share the publisher's authority.

The maintenance job is now read-only and has no GitHub write credential; checkout persistence is disabled and the
OpenAI key exists only during configuration validation and Codex execution. Generated changes cross jobs only as a
binary patch artifact. A separate publisher applies the patch without executing generated code, scans it with
Gitleaks, then uses a step-scoped GitHub token to push an isolated branch and open a review-only PR. The publisher
cannot access the OpenAI key. Repository policy and mutation tests reject reintroducing the combined credentials,
persisted checkout tokens, missing patch scan, or OpenAI exposure in the publisher.

The `CODEX_AUTONOMY_ENABLED` owner gate remains unchanged and the workflow was not enabled or dispatched. AUT-001
and BLK-005 still govern whether it may ever run.

## Branch workflow credential isolation

SEC-012 (PR #282, merged as `a7545ae`) found two more mixed trust boundaries. `ai-model.yml` and
`twin-photos.yml` executed repository Python from `claude/**` branches while their jobs held top-level
`contents: write` and checkout persisted the GitHub credential. Compromised generation code could therefore reuse
publisher authority; the AI job could overwrite the shared `ai-model` release before its branch was merged.

Both generation jobs are now explicitly read-only, receive no `GH_TOKEN`/`github.token`, and check out without
persisted credentials. The AI build transfers only model output to a checkout-free publisher that is gated to
`refs/heads/main`. Twin Photos transfers only a binary patch built from the pre-existing output allowlist. Its
publisher applies but does not execute that patch, scans the patch with Gitleaks, and receives the GitHub token only
in the final push step. Policy and mutation tests reject a branch-capable AI release gate, persisted build
credentials, a fetch-job token, or a missing pre-push secret scan.

The first post-merge AI run (`49293016007`) validated the boundary in GitHub Actions: the read-only build completed
in 3m53s, then the separate main-only publisher downloaded its artifact and completed in 41s. Tests, Security and
real-handler integration also passed on merge commit `a7545ae`; Twin Photos did not run from `main`.

This boundary protects against executed repository/generator code reusing a publisher credential. GitHub actors
who are independently authorized to change workflow definitions remain governed by repository branch protection
and Actions policy; workflow code cannot remove that platform-level authority by itself.

## Data pipeline publisher and production-configuration isolation

SEC-013 (PR #289, merged as `1490afe`) found that `catalog.yml`, `basemap.yml` and `trails.yml` combined execution
of generator/repository code with `contents: write` and GitHub Release mutation. In addition, a collaborator could
select a non-`main` ref for a manual basemap, trails, forests or forest-type run and reach jobs that execute the
selected repository code while receiving Supabase management credentials through the repository's composite
public-config action. The affected checkouts also persisted their GitHub credential.

Catalog, basemap and trails generation jobs are now explicitly read-only and use non-persisted checkout credentials.
Generated outputs cross the job boundary only as Actions artifacts. Separate main-only publishers download those
artifacts without checkout, repository-code execution or production secrets; only those jobs receive scoped
`contents: write`, and `GH_TOKEN` exists only in their release step. Basemap keeps a per-region artifact and publisher
matrix, while publication waits for the complete build matrix. The secret-bearing jobs in basemap, trails, forests
and forest-type are main-gated, including jobs that invoke the local public-config action.

Repository policy and mutation tests reject direct release publication by a producer, a publisher checkout, missing
main gates, persisted credentials in protected data jobs and restoration of catalog's former top-level write scope.
The first post-merge catalog run (`49556567000`) validated the real boundary: its read-only producer uploaded the
artifact, then the checkout-free publisher downloaded and published it successfully. Tests, Security and real-handler
integration also passed on merge commit `1490afe`. Basemap, trails, forests and forest-type were not manually
dispatched; their scheduled or owner-run production paths therefore retain live-runtime verification as a residual.

As with SEC-011 and SEC-012, this separation limits what executed generator code can do with credentials already
issued to its job. It does not replace branch protection or GitHub Actions policy for actors who can modify workflow
definitions in `main`.

## Privileged workflow ref isolation

SEC-014 (PR #295, merged as `2a08d6b`) found that Supabase deploy, Android Store, production smoke and admin reset
allowed a manually supplied Git ref to select the repository code executed in a job with production credentials or
mutation authority. Season replay additionally exposed Supabase management configuration at workflow scope, so
same-repository pull-request code could inherit production configuration even though its database lookup was not
needed for PR validation.

Every privileged job is now gated to reviewed `main`. Deploy, store, smoke and season replay use non-persisted
checkout credentials. Admin reset keeps its Supabase credentials on the single mutation step. Season replay gives
pull requests no production configuration and skips the database-rules step there, preserving a checked-in fallback
for safe validation; only a main manual run may load production rules. Repository policy and mutation tests reject
missing main gates, persisted credentials, broadened secret scope and restoration of database access on pull requests.

Hosted PR checks confirmed the PR-safe season replay: the job passed while `Rules from database` was skipped. On the
merge commit, Tests, Security and real-handler integration passed. The change to `deploy.yml` also matched its
existing main-push trigger, so run `49617505951` automatically validated and completed fresh-database migrations,
SQL/security checks and the production deploy from reviewed `main`. SEC-014 added no migration, Edge Function or
product-code change, and no privileged workflow was manually dispatched.

This control prevents manual ref selection or PR execution from crossing the production credential boundary. It
does not replace branch protection and GitHub Actions policy for actors independently authorized to modify workflow
definitions or repository secrets.

## Wave alerts OIDC ref isolation

SEC-015 (PR #299, merged as `2858fee`) found that the manual Wave alerts trigger could select an arbitrary branch while the job retained
`id-token: write` and executed the selected branch's `scripts/ci/run-wave-alerts.mjs`. The server-side verifier
correctly rejects a non-main token for the Wave alerts audience, but that does not constrain the workflow runner's
ability to request GitHub OIDC tokens for other audiences configured elsewhere.

The OIDC-capable job is now gated to `refs/heads/main` before permissions, secrets or repository code are available,
and checkout does not persist the GitHub repository credential. The guarded runner, exact project audience and
server-side immutable claim checks remain defense in depth. Repository policy and mutation tests reject either a
broadened job ref or restored checkout credential persistence.

This change does not claim that repository code on reviewed `main` is untrusted: the scheduled operation necessarily
executes the reviewed runner with OIDC capability. Branch protection and workflow-change review remain the outer
trust boundary.

Hosted PR checks passed (15 successful, 3 expected skips), and post-merge Tests, Security and real-handler
integration passed. GitHub reports scheduled run `49690625408` as successful on `main` at the SEC-015 head SHA, but
its creation timestamp precedes the recorded merge timestamp; the next scheduled run is retained as the unambiguous
post-merge runtime confirmation.

## Privacy controls observed

- Public mushroom picks use server-derived display geometry while owners receive exact coordinates.
- Signed upload paths are bound to the authenticated user and the server rewrites final images after metadata validation.
- Guardian route details check owner or accepted Guardian membership.
- Friend profile responses intentionally omit coordinates, phone, email, points, and region.
- Local recognition is designed to keep recognition photos on-device.

The repository's existing Deno and SQL suites exercise foreign pick IDs, precise-coordinate isolation,
private picks, Guardian tracks, friendships and trophies. SEC-006 adds the previously missing direct storage
RLS test for two authenticated users, anon and the server-only final-photo prefix. Deployed endpoint
responses remain unverified without staging.

## Required negative tests

- anonymous and authenticated roles cannot call administrative RPCs — covered by security_definer_privileges.sql (PR #109)
- a user cannot read another user's precise pick coordinates — covered by `rls_picks_map.sql`,
  `rls_picks_adr018.sql` and `v1/picks-map.test.ts`
- a non-Guardian cannot read route or last-location data — covered by `rls_guardian_in_app.sql` and
  `v1/guardian.test.ts`
- blocked users disappear from search and profile access — covered by `rls_friends.sql` and
  `v1/friends.test.ts`
- upload URLs cannot target another user's prefix or overwrite verified photos — handler coverage in
  `v1/picks.test.ts`; direct storage RLS coverage added by `rls_storage_picks.sql` in SEC-006
- guests cannot create public picks, Guardian sessions, or SOS server events
- service jobs reject missing, anon, user, expired, and malformed bearer tokens

## Secret handling

No secret value was printed or copied. The repository contains a documented public test keystore. Real signing keys, service-role keys, webhook secrets, Firebase credentials, and OpenAI credentials must remain in secure CI or environment settings.
