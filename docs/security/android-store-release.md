# Android store signing checklist

The rolling Android test APK uses the public test key. It is not suitable for
Google Play. The store workflow is a manual, main-only signed AAB build; it
uploads an artifact for review and does not publish it to Google Play.

## Before enabling hosted signing

1. Protect `main` in GitHub Settings → Rules: require a PR and start with
   reliable job checks that report on every PR, such as the jobs from Tests
   and Security. Verify the exact check names on a recent PR and review who
   can bypass the rules. A branch condition in a workflow is not a ruleset.
   - Do not make `Build test APK` universally required as configured today.
     Its workflow filters by changed paths, so unrelated PRs would wait for
     a check that never reports. If Android must block merging, first add a
     gate that reports on every PR and passes only for out-of-scope changes
     or a successful in-scope APK build. Verify it on both kinds of PR.
   - Treat real-handler Integration as a separate candidate after verifying
     its reliability across PRs. It uses local Supabase and is not currently
     a deployment prerequisite; deployment calls the reusable Tests workflow.
2. Prefer owner-held local upload signing if a hosted build is unnecessary.
   Otherwise create a dedicated GitHub Environment for Android store signing
   and restrict deployment to the branch named exactly `main`. Agree on any
   required reviewer with the owner. A maintainer must review the settings
   before a signing job references the environment.
3. In a separate reviewed change, bind the signing job to that environment
   and scope the four Android signing credentials there. Confirm that no
   repository-wide or organization-wide copies make them available outside
   that environment. Do not copy values into tickets, PRs or build logs.
4. With an owner-authorized build, verify the AAB's upload-certificate
   fingerprint against the expected certificate before uploading it in Play
   Console. Do not use the public APK key. Do not use real keys in PR tests.

## Verification layers

- `node scripts/ci/check-android-signing.mjs` checks the source boundary;
  `node scripts/ci/check-workflow-permissions.mjs` checks workflow credentials.
- `node --test scripts/ci/*.test.mjs` runs the repository policy regressions.
  These checks do not inspect GitHub Environment settings or a real upload key.
- Review the GitHub settings for effective protections and scopes before
  claiming the signing boundary is enforced by the platform.
- For the public repository, review Dependabot alerts, GitHub secret scanning
  and push protection separately. Gitleaks in CI does not replace those
  platform settings.
