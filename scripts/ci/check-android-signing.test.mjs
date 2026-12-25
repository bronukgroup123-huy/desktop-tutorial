import assert from "node:assert/strict";
import test from "node:test";
import { validateAndroidSigningSeparation } from "./check-android-signing.mjs";

const gradle = `
val useTestSigning = requireReleaseSigningValue == "false"
if (!useTestSigning && file.exists()) file.inputStream().use { load(it) }
val hasReleaseKey = true
val requireReleaseSigning = providers.gradleProperty("requireReleaseSigning").orNull == "true"
if (configured.isNotEmpty() && !hasReleaseKey) {
  throw GradleException("Incomplete Android release signing configuration")
}
if (requireReleaseSigning && !hasReleaseKey) {
  throw GradleException("Store signing is required")
}`;

const testWorkflow = `
on:
  push:
jobs:
  build:
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - name: Build config (.env)
        if: github.ref == 'refs/heads/main'
        env:
          SUPABASE_URL: \${{ secrets.SUPABASE_URL }}
          SUPABASE_PUBLISHABLE_KEY: \${{ secrets.SUPABASE_PUBLISHABLE_KEY }}
      - name: Firebase config (optional)
        if: github.ref == 'refs/heads/main'
        env:
          GOOGLE_SERVICES_JSON: \${{ secrets.GOOGLE_SERVICES_JSON }}
      - name: Unconfigured non-main build
        if: github.ref != 'refs/heads/main'
        run: |
          printf 'SUPABASE_URL=\\nSUPABASE_PUBLISHABLE_KEY=\\n' > .env
          rm -f android/app/google-services.json
      - name: Build test APK
        env:
          ORG_GRADLE_PROJECT_requireReleaseSigning: 'false'
        run: flutter build apk --release && mv app-release.apk mushroom-radar-test.apk
`;

const storeWorkflow = `
on:
  workflow_dispatch:
jobs:
  build-store:
    steps:
      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567 # v7
      - name: Require Firebase config (Guardian alarms)
        env:
          GOOGLE_SERVICES_JSON: \${{ secrets.GOOGLE_SERVICES_JSON }}
        run: |
          if [ -z "$GOOGLE_SERVICES_JSON" ]; then
            exit 1
          fi
      - name: Dependencies
        run: flutter pub get
      - name: Build signed store AAB
        env:
          A: \${{ secrets.ANDROID_KEYSTORE_BASE64 }}
          B: \${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          C: \${{ secrets.ANDROID_KEY_ALIAS }}
          D: \${{ secrets.ANDROID_KEY_PASSWORD }}
          ORG_GRADLE_PROJECT_requireReleaseSigning: 'true'
        run: |
          missing=0
          for secret_name in KEYSTORE_BASE64 KEYSTORE_PASSWORD KEY_ALIAS KEY_PASSWORD; do true; done
          if [ "$missing" -ne 0 ]; then exit 1; fi
          trap 'rm -f android/key.properties android/app/release.jks' EXIT
          unset KEYSTORE_BASE64 KEYSTORE_PASSWORD KEY_ALIAS KEY_PASSWORD
          flutter build appbundle --release --no-pub
`;

test("valid setup separates test APK from a fail-closed store AAB", () => {
  assert.deepEqual(
    validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow }),
    { signingSecrets: 4 },
  );
});

test("store bundle cannot be built without Firebase for Guardian alarms", () => {
  const silent = storeWorkflow.replace("            exit 1\n          fi\n      - name: Dependencies", "            echo skip\n          fi\n      - name: Dependencies");
  assert.notEqual(silent, storeWorkflow);
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow: silent }),
    /Firebase config for Guardian alarms/,
  );
});

test("store workflow cannot run automatically", () => {
  const automatic = storeWorkflow.replace("  workflow_dispatch:", "  push:");
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow: automatic }),
    /store bundle workflow must be manual-only|must not run on push/,
  );
});

test("test workflow cannot receive a store signing secret", () => {
  const unsafeTest = `${testWorkflow}\n# \${{ secrets.ANDROID_KEYSTORE_BASE64 }}`;
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow: unsafeTest, storeWorkflow }),
    /test APK workflow must not receive store signing secrets/,
  );
});

test("non-main Android code cannot receive the production Supabase client config", () => {
  const unsafeTest = testWorkflow.replace(
    "        if: github.ref == 'refs/heads/main'",
    "        if: github.ref != ''",
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow: unsafeTest, storeWorkflow }),
    /Supabase client config must be limited to main/,
  );
});

test("non-main Android code cannot receive the production Firebase client config", () => {
  const unsafeTest = testWorkflow.replace(
    "      - name: Firebase config (optional)\n        if: github.ref == 'refs/heads/main'",
    "      - name: Firebase config (optional)\n        if: github.ref != ''",
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow: unsafeTest, storeWorkflow }),
    /Firebase client config must be limited to main/,
  );
});

test("non-main Android fallback must remove every production client config", () => {
  const unsafeTest = testWorkflow.replace(
    "          rm -f android/app/google-services.json",
    "          echo keep-firebase-config",
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow: unsafeTest, storeWorkflow }),
    /fallback must clear production client configuration/,
  );
});

test("test APK checkout cannot persist the repository credential", () => {
  const unsafeTest = testWorkflow.replace("persist-credentials: false", "persist-credentials: true");
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow: unsafeTest, storeWorkflow }),
    /checkout must not persist/,
  );
});

test("store workflow must enable the Gradle fail-closed guard", () => {
  const unguarded = storeWorkflow.replace(
    "ORG_GRADLE_PROJECT_requireReleaseSigning: 'true'",
    "ORG_GRADLE_PROJECT_requireReleaseSigning: 'false'",
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow: unguarded }),
    /store bundle workflow must require real release signing/,
  );
});

test("store workflow must reject empty signing secrets before Gradle", () => {
  const noEarlyCheck = storeWorkflow.replace(
    'if [ "$missing" -ne 0 ]; then exit 1; fi',
    'echo "continue"',
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow: noEarlyCheck }),
    /store bundle workflow must fail early when any signing secret is empty/,
  );
});

test("partial signing configuration must be rejected by Gradle", () => {
  const permissiveGradle = gradle.replace(
    'throw GradleException("Incomplete Android release signing configuration")',
    'println("incomplete")',
  );
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle: permissiveGradle, testWorkflow, storeWorkflow }),
    /Gradle must reject partial release signing configuration/,
  );
});

test("explicit test signing ignores release properties", () => {
  const unsafe = gradle.replace("!useTestSigning && file.exists()", "file.exists()");
  assert.throws(
    () => validateAndroidSigningSeparation({ gradle: unsafe, testWorkflow, storeWorkflow }),
    /explicit test mode must ignore store key properties/,
  );
});

for (const [name, changed, error] of [
  ["floating action", storeWorkflow.replace(/@[0-9a-f]{40} # v7/, "@v7"), /pinned to full commit SHAs/],
  ["dependency cache", storeWorkflow.replace("# v7", "# v7\n        with:\n          cache: gradle"), /must not reuse dependency caches/],
  ["dependency resolution during signing", storeWorkflow.replace(" --no-pub", ""), /no pub resolution/],
  ["cleanup removal", storeWorkflow.replace("trap 'rm -f", "echo 'rm -f"), /remove signing material/],
  ["unscoped secrets", storeWorkflow + "\nenv:\n  KEY: \${{ secrets.ANDROID_KEYSTORE_BASE64 }}", /exposes ANDROID_KEYSTORE_BASE64 outside/],
]) {
  test(`store signing rejects ${name}`, () => {
    assert.throws(
      () => validateAndroidSigningSeparation({ gradle, testWorkflow, storeWorkflow: changed }),
      error,
    );
  });
}
