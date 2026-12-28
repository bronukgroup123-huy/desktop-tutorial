# Blockers and owner dependencies

Updated 2026-11-22 (second pass). Items marked «owner» need the owner; the agent continues with other work.

## BLK-001 — GitHub API authentication in the Codex runtime
- Status: resolved in the 2026-11-24 interactive runtime. `gh auth status`, REST/GraphQL PR reads and Actions
  metadata reads succeed as `bronukgroup123-huy`. Recheck authentication in each fresh runtime; this does not
  authorize merges, production changes or direct pushes to `main`.

## BLK-002 / BLK-003 / BLK-004 — Deno hosts, Flutter SDK, disposable database
- Status: resolved in the Claude runtime. Deno uses only jsr/npm packages from `deno.lock` (deno.land
  is blocked and no longer needed); Flutter 3.47.9 runs; all migrations and SQL tests run on local PostgreSQL 16 +
  PostGIS + pg_cron (scripts/dev/local-db/run.sh). A new container restores tools with
  scripts/agent/bootstrap.sh. The restored Codex instance still has an incomplete Flutter cache because
  `storage.googleapis.com` is denied. Onboarding draft revision 5 adds that domain plus tested-version setup
  instructions; the owner must Review/Save and Publish it before reproducibility can be validated in a new
  task. Node/Git work is not blocked.

## BLK-005 — Codex API automation paused by owner
- Status: paused_owner_choice (2026-11-22). The owner will use Codex only in this interactive environment
  for now and will not use the Codex API.
- Effect: do not merge or activate `codex/aut-001-five-hour-cycle`, request an API key, or claim five-hour
  Codex continuation. Interactive work resumes only after the owner sends a new message such as «Продовжуй».
- Reopening: requires a future explicit owner decision plus budget/limit and first-run verification.

## BLK-006 — iOS release infrastructure (owner)
- Status: blocked. No iOS target, macOS runner, Apple signing or Apple Developer access.

## BLK-007 — no staging Supabase project (owner)
- Status: blocked. Security fixes are verified on a local fresh database and in CI, but deployed behavior
  (e.g. 401 on internal jobs) can only be checked after merge on production. A staging project with its own
  secrets would allow pre-merge verification.

## BLK-008 — merges and production deployment (owner)
- Status: by design. The agent never merges. Merging anything under supabase/** deploys to production via
  deploy.yml. PRs #108–115 and #117–119 are merged. PR #116 is the only open agent-authored PR, is docs-only,
  conflicts with `main`, and contains statuses superseded by those merges; do not merge it unchanged.

## BLK-009 — product/legal decisions before publication (owner)
- Open-Meteo commercial key, privacy policy and terms, Apple sign-in (BACKEND_PLAN §5.1).
- Retention of legacy Guardian v0 data tables after SEC-005 retires the endpoints.
- WEB-001 resolved 2026-11-26: owner removed Vercel; web-guardian deleted. Remaining owner action: Supabase Auth
  Site URL → `ua.mushroomradar.app://login-callback/` (dashboard; config.toml is not pushed).
- Privacy policy needs a public URL for Google Play (no web host now; GitHub Pages is a free option).

## BLK-010 — device-level verification (owner)
- Status: blocked. FPS, memory, battery, background location, push delivery and OAuth on real Android
  devices need the owner's devices or a device farm. The agent measures what is possible in tests.

## BLK-011 — Android store signing identity (owner)
- Status: blocked until publication preparation. The manual store workflow requires
  `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
  `ANDROID_KEY_PASSWORD`. The public repository test key must never be reused as the Google Play identity.

## BLK-012 — Claude scheduled cycle outage and policy confirmation (owner)
- 2026-11-22 12:35 → 2026-11-25 00:35 UTC: the Claude session worker kept restarting, so 15 scheduled runs
  queued and none executed. On 2026-11-25 the backlog was processed as one run (no catch-up burst).
- The backlog header (PR #120) now says work is manual/interactive; AUT-001 records that choice for Codex.
  The Claude cycle still follows the owner's master prompt of 2026-11-22 and AUTONOMY.md. Owner: if the Claude
  cycle should stop too, disable the scheduled task «Mushroom Radar — autonomous cycle» (or say so in a PR);
  the agent will then only work after owner messages.

## BLK-013 — B3.10 knowledge tests need a design session (owner) — RESOLVED 2026-11-26
- Resolved: designed with the owner, recorded as ADR-023; work proceeds module by module, each read by the owner.
- Owner (2026-11-26): B3.10 must be discussed and worked out in detail before implementation.
- Needed from the owner: modules and question sources, pass rules, retakes, what the certificate unlocks.
- The agent does not start B3.10 until then.

## BLK-014 — B3.12 reports on picks: who confirms a report? (owner) — RESOLVED 2026-12-02
- Owner decision 2026-12-02: **no reports on picks for now** — there is no moderation. B3.12 is postponed until a
  moderator exists; nothing to build. (History below.)
- Owner decision 2026-12-27: reports **on the photo only**, with a reason from a list; three registered people hide the
  photo, the pick and the rating stay as they are. Done in `20261227100000_pick_photo_check_reports`.
- Status was: blocked (2026-11-28). ADR-018 §18.4 layer 3 says «скарга → повторна перевірка; підтверджена скарга −50
  автору», but the reviewer group that would re-check was abolished by ADR-019 §19.5. Nobody can confirm a report,
  so the −50 cannot be applied fairly, and an automatic −50 would let a few people punish anyone.
- Options:
  1. **Recommended:** reports only hide. N independent reports (e.g. 3 from different accounts, Лісовик+, not friends
     of each other) hide the public pick from the map at once (it stays private for the author, who is told why).
     The −50 is applied only when the owner confirms the report (SQL / later an admin screen); unconfirmed after
     30 days — the pick returns and nothing is deducted.
  2. Automatic −50 after N reports, no human — fastest, but abusable by a group.
  3. Leave B3.12 until there is a moderator (the «Поскаржитися» on answers/messages stays as now).
- Needed from the owner: pick an option (and N), and who moderates (only the owner for now?).

## BLK-015 — B9.6 «спори»: nothing to spend them on after the avatar constructor was removed (owner) — RESOLVED 2026-12-02
- Owner 2026-12-02: «спори беремо, довести логіку й зробити задачі» — logic in ADR-021 §21.6.1, tasks B9.6a–f in
  BACKLOG. Three small open questions there (album size, Pro +100, gift = buy or duplicate).
- 2026-12-02: owner asked for more ideas — what else spores could buy or exchange besides gifts. Proposal sent in chat
  (profile/map cosmetics, share-card designs, collectible sticker album with trading duplicates between friends; not
  extra limits, not Pro, not money). Still open until the owner picks.
- Status: blocked (2026-11-28). ADR-021 §21.6 prices spores mostly in avatar details and avatar animations, but
  §21.7 (PO 2026-11-21) removed the constructor: avatars are 40 ready pictures unlocked by level only («Pro / спори —
  поки ні»). The only remaining sink is gift stickers, and their art (simple / animated / scene) does not exist yet.
  Rule «спершу ціни, потім нарахування» (PO 2026-11-17) means accruals should not start before something is buyable.
- Options:
  1. **Recommended:** spores buy gift stickers only (10 / 40 / 80) — start with a small set of static gift stickers
     (owner draws ~12, prompts can be prepared like the passport stickers), animated ones later; accruals start with
     the shop; avatar items removed from the price table.
  2. Sell extra avatars outside the level ladder (e.g. seasonal, 60–120) — keeps «level avatars are not for sale».
  3. Avatar frame effects / animations (sleep, dance, sneeze) on the ready pictures — needs animation work per avatar.
  4. Postpone B9.6 entirely; profile keeps «Подарунки — скоро».
- Needed from the owner: what spores buy at launch, and whether to prepare prompts for the gift sticker set.

## BLK-016 — B2.5 forest summary: show the 7-day count of verified picks? (owner) — RESOLVED 2026-12-02
- Owner decision 2026-12-02: option 1 — **drop the count**. The summary shows forest type, age, area, source and the
  top 1–2 forecast species, no community data. B2.5 is ready.
- Status was: open question (2026-11-28); the rest of B2.5 is ready. The plan row includes «кількість verified-тук-туків
  за 7 днів» for the tapped forest. That is the same «go here, everyone» signal the owner rejected for the heatmap
  (ADR-010 §10.7: crowds, lag, discourages people from adding points).
- Options:
  1. **Recommended:** drop the count; the summary shows forest type, age, area, source and the top 1–2 species of the
     forecast (no community data).
  2. Keep only a coarse word («були знахідки цього тижня» / nothing) with a minimum threshold.
  3. Keep the count as planned.
- Needed from the owner: pick an option. Until then B2.5 is not started (it would ship with or without the field).

## BLK-017 — B3.0b production activation of automatic photo deletion (owner) — DRY-RUN OBSERVATION
- 2026-12-02: owner explicitly authorized stage 2 implementation with 72 h for abandoned drafts/orphans, 30 days
  for soft-deleted picks and at most 500 successful deletions per run. The code/config/reporting work is assigned to
  Codex in PR #204 (`codex/b3-0b-stage2-deletion`); it must not be auto-merged and production `delete` must not be
  enabled.
- Stage 1 #196 remains the deployed behavior: the nightly job runs in `dry_run` and stores aggregates only. Stage 2
  keeps `dry_run` as the migration/config default and ignores any client/request attempt to select a mode.
- Remaining owner decision after stage 2 is merged: observe the per-kind dry-run counters for one week, then either
  keep `dry_run` or enable `delete` with the documented single SQL update. This blocker now covers activation only,
  not implementation.
- Update 2026-12-07: #204 merged as `fdfd0fd`; its initial deploy failed, then the complete main state deployed
  successfully in run #47336638378 on 2026-12-04 12:46 UTC. The earliest full-week review is therefore after
  2026-12-11 12:46 UTC. Static verification confirms cron uses the Vault `guardian_service_role_key` in
  `x-mr-server-key`, and the handler accepts both legacy service-role and new secret keys. The connected Supabase
  account does not expose the Mushroom Radar project, so the agent could not read `photo_cleanup_runs` aggregates;
  this is an observation-access limitation, not evidence that cron failed. Delete mode remains disabled.
- Found while explaining (2026-12-02), checked in code: three kinds of files stay in bucket `mushroom-photos` forever —
  (1) drafts `<user_id>/<client_id>.<ext>` of abandoned pick forms: the ORIGINAL photo with EXIF (exact GPS, time,
  phone model) — the pick flow strips EXIF only from the final copy; (2) photos of picks the user deleted:
  `delete_pick` only sets `deleted_at`, the file `picks/<id>` stays; (3) photos of deleted accounts:
  `delete_user_account` cascades DB rows, Storage files are not touched — Google Play's account-deletion rule
  expects user data to be deleted. Retry risk is low: the app always re-uploads the photo when it retries a pick.
- Proposal: one cleanup job for all three, in stages — dry run (count/log only), then drafts > 72 h, then files of
  picks deleted > 30 days ago and of deleted accounts; hard cap per run; never touches a file referenced by a live
  pick; SQL/Deno tests; PR without auto-merge.

## BLK-018 — rating points onto chains of checks (owner)
- 2026-12-02 (scheduled run): BACKLOG line «B9.x rating points onto the same chains» is not started. It changes product
  rules, not just code: points for a verified pick, a confirmation or a test would arrive after checks and a hold
  instead of at once, and the level would rise later. Needed from the owner: «так / ні», and if «так» — which rating
  sources get a hold and how long (spores: safe hike 2 h, trophy 72 h, referral 24 h). Until then rating stays as is.

## BLK-019 — daily «Почалась хвиля» job still fails: v1-wave-alerts answers 401 (owner / Codex) — RESOLVED 2026-12-07 (#221)
- Evidence (GitHub Actions, workflow «Wave alerts», scheduled): every run failed 2026-11-26 … 2026-12-04; the runs
  on 2026-12-03 05:02 and 2026-12-04 05:57 UTC — after OPS-001c (#194, `x-mr-server-key`) — end with
  `v1-wave-alerts returned HTTP 401 (unauthorized)`. The `unauthorized` code is our handler's own answer
  (`_shared/v1/wave-alerts.ts`): the key the runner sends is not among the keys the function sees
  (`serverServiceKeys()`: `SUPABASE_SECRET_KEYS.default`, then `SUPABASE_SERVICE_ROLE_KEY`).
- Likely cause (not verified — needs production access, which the agent does not use): the runner picks the
  Management API key named `default` of type `secret` first, while the function's environment either has no
  `SUPABASE_SECRET_KEYS` or a different `default` key; the legacy `service_role` key would then match.
- Codex PR #213 keeps the new secret first and retries the single validated legacy key only after the handler's
  exact `401 unauthorized`; gateway/API and non-auth failures do not retry. Blocking CI is green. The blocker closes
  only after merge and a successful scheduled run; no production workflow was dispatched from the agent branch.
- Effect: no wave push notifications are sent; nothing else is affected (main CI and deploy are green).
- Update 2026-12-06 (Claude, scheduled run): the first scheduled run with #213 (2026-12-06 14:26 UTC, commit
  27625b5) failed the same way: `v1-wave-alerts returned HTTP 401 (unauthorized)`. The log has **no** «retrying with
  the legacy service_role compatibility key» line, so the runner had only one usable key: the Management API
  returned either no default secret or no revealed `service_role` key. That one key is not among the keys the
  function sees. The fallback from #213 could not help.
- What the owner can check (Supabase dashboard, no code change): Project Settings → API Keys — is there a secret
  key named `default`, and are legacy keys enabled? Edge Functions → v1-wave-alerts → logs for the 14:26 UTC call.
  Possible ways out, each needs secrets or production configuration (not for the agent):
  (a) create / rename a secret key `default` so that `SUPABASE_SECRET_KEYS.default` exists in the function
  environment, or re-enable the legacy `service_role` key; (b) a dedicated job secret stored both in GitHub Actions
  secrets and in Edge Function secrets, checked by the handler (needs a small code change by Codex + the owner
  creating the secret).
- Needed: Codex (OPS zone) or the owner checks which keys the Edge Function runtime exposes and aligns the runner
  (e.g. fall back to the legacy `service_role` key on 401) — then one manual «Run workflow». The same key check is
  used by `v1-photo-cleanup` (its nightly dry run may be affected the same way).
- Update 2026-12-07 (Codex): PR #221 removes the Management API key-catalog dependency from Wave alerts. The
  invocation job requests a short-lived GitHub Actions OIDC token and the handler verifies GitHub JWKS plus exact
  project audience, repository/repository ID, `main` ref, workflow, event, hosted-runner and SHA claims. The existing
  server-key path stays available for internal callers, including photo cleanup; #221 does not change or validate
  that separate nightly job. No production call or secret change was made. BLK-019 remains open until #221 is
  merged and a scheduled run or an owner-approved manual run succeeds.
- Update 2026-12-07 after merge: #221 merged as `e387834`; Tests, Integration, Security and deploy on subsequent
  main commits are green. GitHub shows no Wave alerts run after the merge yet. The blocker therefore remains open
  for live confirmation only; the agent did not dispatch the production workflow.
- Update 2026-12-07 16:35 UTC (Claude, scheduled run): still no Wave alerts run after #221. The 05:15 UTC cron did
  not fire at all today (no run of any status for 2026-12-07; 2026-12-02 was skipped the same way), while other
  scheduled workflows (Security 13:40 UTC) ran — GitHub drops or delays scheduled runs under load. Fastest live
  confirmation: the owner runs «Wave alerts» manually (Actions → Wave alerts → Run workflow, `main`); the agent does
  not dispatch it (production call).
- RESOLVED 2026-12-07 20:34 UTC check (Claude): the delayed scheduled run of 2026-12-07 (created 17:00 UTC, run
  47873401757, main 29d55da, OIDC auth from #221) succeeded: `Wave alerts completed: {"users":0,"areas":0,"sent":0,
  "skipped":0}`. Auth works; 0 users because nobody is eligible yet (Pro / Слідопит with areas). No push was sent.

## BLK-020 — «Supabase Preview» on main hangs «in progress» after #209 merged (owner) — RESOLVED 2026-12-06
- Evidence: check «Supabase Preview» (GitHub App `supabase`, not our Actions) on main a8b8fef started 06:20:44 UTC
  and still says «Waiting for branch action run to complete» hours later. On the previous merge (c92f467) it finished
  in 26 s. All our checks on a8b8fef are green, and our «Deploy to Supabase» run applied
  `20261203130000_shop_art_launch.sql` and `20261206100000_pick_markers.sql` to production at 06:23 and deployed the
  functions.
- Likely cause (not verified — the run is visible only in the Supabase dashboard): the Supabase GitHub integration
  also deploys production on every push to main, in parallel with our workflow; its run got stuck.
- Effect: a yellow mark on main only; nothing is blocked (main has no required checks). The agent cannot see, cancel
  or restart it (GitHub refuses writes to other apps' check runs; the agent has no Supabase dashboard access).
- Needed (owner): Supabase dashboard → project → Branches → main → open the run, cancel / retry. Recommended: keep one
  production deployer — turn off the integration's automatic production deploy (Project Settings → Integrations →
  GitHub), because «Deploy to Supabase» (guarded `db push`, function auth classes) already does it.
- 2026-12-06 12:34 UTC: the check on a8b8fef finished `success` at 10:45 UTC; on later main commits (eedff68, 8ed9761,
  475c295) it completes normally. Closed. The recommendation to keep one production deployer stays open as advice.

## BLK-021 — high-resolution map backdrop art (owner) — RESOLVED 2026-12-10 (#238, #240)
- Owner 2026-12-10: keep the current look (soft backdrop, map «above» it) but remove pixelation on zoom; optionally a
  subtle tilt-parallax. Cause: the art is a 256×256 indexed-palette tile, upscaled ~5× on a phone at the start view.
- Agreed direction: one non-repeating screen-sized «wallpaper» (9:16, ideally 2160×3840, ≥ 1152×2048) with a margin for
  motion, the same for all regions, shown behind a translucent map outside the region (fallback: the current
  ground-anchored image layer if the translucent surface costs frames). The agent gave the owner a style reference and an
  image-generation prompt; the owner generates the art.
- Needed (owner): send 1–3 generated images in chat. Then the agent prototypes (Flutter, UI-005 follow-up), with
  parallax behind a switch and off when the system «reduce motion» setting is on.
- 2026-12-10: the owner sent the art (1055×1491); shipped as a wallpaper behind the translucent map (#238) with baked
  blur/haze and a soft region shadow (#240). Open: device check of smoothness (translucentTextureView) and the blur
  strength; a larger art (2160×3840) would make the backdrop sharper still.

## BLK-022 — great tit frame-by-frame scene for the shop (owner) — CANCELLED 2026-12-11
- Owner 2026-12-11: the «Значок моїх точок» panel gets a great tit that behaves like a real one; seven separate poses are
  not enough — a full frame-by-frame scene is needed.
- Agreed direction: the owner generates short image-to-video clips on a solid #00FF00 background with a static camera —
  (1) perched loop 4–6 s, (2) take-off ~1 s, (3) flight cycle 1–2 s, (4) landing ~1 s. The agent cuts frames with ffmpeg,
  keys out the background, aligns them and ships animated WebP clips decoded frame by frame (one frame in memory).
- Prepared: the cut and aligned poses and the branch in `flutter_client/design/tit/` (branch claude/shop-tit).
- Needed (owner): the clips (at least clip 1), in chat or uploaded to `flutter_client/design/tit/` on GitHub.
- 2026-12-11: the owner cancelled the bird («затратна анімація»). The cut poses stay only in branch claude/shop-tit.

## BLK-023 — group trips (B8) need the owner's scope
- Raised 2026-12-13 (Claude). The friend's table shows «Груповий похід — скоро». Before building: meeting point, who
  sees whom on the map, whether the organiser is everyone's Guardian, invites and limits, what happens offline.
- Needs: the owner's description of how a group trip works.

## BLK-024 — certificate needs all 7 «Навчання» modules, only 2 are published
- Raised 2026-12-14 (Claude). `quiz_submit` certifies only when every curriculum module (published or not) has a passed
  scored result. Published now: `app`, `forest`; the other 5 are unpublished, so nobody can get the cabin certificate
  or its +50 spores yet (UI-023, PR #278).
- Needs: the owner's choice — publish the remaining modules, or certify on all *published* modules (a server change;
  then decide whether users certified early keep it when new modules are published).
