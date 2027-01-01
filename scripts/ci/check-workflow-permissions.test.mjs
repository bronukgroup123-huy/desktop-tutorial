import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  checkRepository,
  validateAiModelPublisherIsolation,
  validateNativeBundleIsolation,
  pinsAsMajors,
  validateActionPins,
  validateContainerPins,
  validateContainerStructure,
  parsePlainYaml,
  validatePythonPins,
  validateRemoteImports,
  validateAutonomyCredentialIsolation,
  validateArtifactActionMajors,
  validateBasemapToolchain,
  validateCacheActionMajors,
  validateCheckoutActionMajor,
  validateDataPublisherIsolation,
  validateDataWorkflowSafety,
  validateSecurityScanCheckout,
  validatePrivilegedWorkflowRefIsolation,
  validateProductionSecretScope,
  validateReleaseActionMajor,
  validateSetupDenoActionMajor,
  validateSupabaseSetupCliAction,
  validateSetupJavaActionMajor,
  validateSetupNodeActionMajor,
  validateSetupPythonActionMajor,
  validateSmokeSecretMasking,
  validateShiftedClockDeno,
  validateTwinPhotosPublisherIsolation,
  validateWaveAlertWorkflow,
  validateWorkflowPermissions,
} from "./check-workflow-permissions.mjs";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");

/** Процес у вигляді, який читають перевірки: SHA вже замінено основною версією. */
const workflow = (file) => pinsAsMajors(readFileSync(resolve(root, ".github/workflows", file), "utf8"));

test("all repository workflows declare reviewed top-level permissions", () => {
  assert.deepEqual(checkRepository(root), {
    workflows: 19,
    writeScoped: [],
  });
});

test("isolated Android native bundle cannot receive secrets or publish", () => {
  const source = workflow("android-native-bundle.yml");
  assert.doesNotThrow(() => validateNativeBundleIsolation(source));
  const mutations = [
    ["write token", source.replace("  contents: read", "  contents: write")],
    ["privileged trigger", source.replace("  pull_request:", "  pull_request_target:")],
    ["secret context", source + "\n# secrets.SUPABASE_URL\n"],
    ["artifact publication", source + "\n      - uses: actions/upload-artifact@v7\n"],
    ["store signing", source.replace("requireReleaseSigning: 'false'", "requireReleaseSigning: 'true'")],
    ["missing native check", source.replace("bash ../scripts/ci/check-android-bundle-pages.sh", "bash ../scripts/ci/skip-native-check.sh")],
    ["missing billing check", source.replace("python ../scripts/ci/check-billing-bundle.py --test-apk", "python ../scripts/ci/skip-billing-check.py")],
    ["job permissions", source.replace("    runs-on: ubuntu-latest", "    permissions: write-all\n    runs-on: ubuntu-latest")],
    ["environment secrets", source.replace("    runs-on: ubuntu-latest", "    environment: production\n    runs-on: ubuntu-latest")],
    ["persisted token", source.replace("persist-credentials: false", "persist-credentials: true")],
  ];
  for (const [name, altered] of mutations) {
    assert.notEqual(altered, source, `mutation did not change workflow: ${name}`);
    assert.throws(() => validateNativeBundleIsolation(altered), name);
  }
});

for (const file of [
  "admin-reset-analysis-limit.yml",
  "android-store.yml",
  "deploy.yml",
  "season-replay.yml",
  "smoke-test.yml",
]) {
  test(`${file} keeps its production-capable job on main`, () => {
    const source = workflow(file);
    assert.doesNotThrow(() => validatePrivilegedWorkflowRefIsolation(file, source));
  });
}

test("privileged workflows keep production secrets out of workflow and job scope", () => {
  for (const file of [
    "admin-reset-analysis-limit.yml",
    "android-store.yml",
    "deploy.yml",
    "season-replay.yml",
    "smoke-test.yml",
  ]) {
    const source = workflow(file);
    assert.doesNotThrow(() => validateProductionSecretScope(file, source));
  }
});

test("production deploy cannot regain a non-main manual path", () => {
  const source = workflow("deploy.yml").replace(
    "    if: github.ref == 'refs/heads/main'",
    "    if: github.ref != ''",
  );
  assert.throws(
    () => validatePrivilegedWorkflowRefIsolation("deploy.yml", source),
    /must be limited to main/,
  );
});

test("store signing checkout cannot persist a repository credential", () => {
  const source = workflow("android-store.yml").replace(
    "          persist-credentials: false",
    "          persist-credentials: true",
  );
  assert.throws(
    () => validatePrivilegedWorkflowRefIsolation("android-store.yml", source),
    /checkout cannot persist/,
  );
});

test("season replay cannot expose management credentials to pull-request code", () => {
  const source = workflow("season-replay.yml").replace(
    "permissions:\n  contents: read",
    "permissions:\n  contents: read\n\nenv:\n  SUPABASE_ACCESS_TOKEN: ${{ secrets.SUPABASE_ACCESS_TOKEN }}",
  );
  assert.throws(
    () => validateProductionSecretScope("season-replay.yml", source),
    /secrets are exposed at workflow scope/,
  );
});

test("data generators are isolated from main-only release publishers", () => {
  for (const file of ["basemap.yml", "catalog.yml", "trails.yml"]) {
    const source = workflow(file);
    assert.doesNotThrow(() => validateDataPublisherIsolation(file, source));
  }
});

test("catalog generation cannot regain release write permission", () => {
  const source = workflow("catalog.yml").replace(
    "  photos:\n    permissions:\n      contents: read",
    "  photos:\n    permissions:\n      contents: write",
  );
  assert.throws(() => validateDataPublisherIsolation("catalog.yml", source), /photos job must be read-only.*cannot publish directly/s);
});

test("basemap publication cannot run from a non-main ref", () => {
  const source = workflow("basemap.yml").replace(
    "if: github.ref == 'refs/heads/main' && (github.event.inputs.publish == 'true' || github.event_name == 'schedule')",
    "if: github.ref != '' && (github.event.inputs.publish == 'true' || github.event_name == 'schedule')",
  );
  assert.throws(() => validateDataPublisherIsolation("basemap.yml", source), /publisher must be limited to main/);
});

test("trails publisher cannot check out generated repository code", () => {
  const source = workflow("trails.yml").replace(
    "    steps:\n      - name: Download generated trails",
    "    steps:\n      - uses: actions/checkout@v7\n      - name: Download generated trails",
  );
  assert.throws(() => validateDataPublisherIsolation("trails.yml", source), /must not check out or execute repository code/);
});

test("secret-bearing forest generation cannot run from a non-main ref", () => {
  const source = workflow("forests.yml").replace(
    "    if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'",
    "    if: github.event_name != 'pull_request'",
  );
  assert.throws(() => validateDataWorkflowSafety("forests.yml", source), /build job must be limited to main/);
});

test("forest-type region secrets cannot be exposed on a manually selected branch", () => {
  const source = workflow("forest-type-pilot.yml").replace(
    "    if: github.event_name == 'pull_request' || github.ref == 'refs/heads/main'",
    "    if: github.event_name == 'pull_request' || github.ref != ''",
  );
  assert.throws(() => validateDataWorkflowSafety("forest-type-pilot.yml", source), /regions job must be limited to main/);
});

test("AI model build is isolated from the main-only release publisher", () => {
  const source = workflow("ai-model.yml");
  assert.doesNotThrow(() => validateAiModelPublisherIsolation(source));
});

test("AI model branch builds cannot publish a shared release", () => {
  const source = workflow("ai-model.yml").replace(
    "    if: github.ref == 'refs/heads/main'",
    "    if: github.ref != ''",
  );
  assert.throws(() => validateAiModelPublisherIsolation(source), /releases must publish only from main/);
});

test("AI model build checkout cannot persist repository credentials", () => {
  const source = workflow("ai-model.yml").replace(
    "          persist-credentials: false",
    "          persist-credentials: true",
  );
  assert.throws(() => validateAiModelPublisherIsolation(source), /build checkout cannot persist credentials/);
});

test("twin photo fetch is isolated from its branch publisher", () => {
  const source = workflow("twin-photos.yml");
  assert.doesNotThrow(() => validateTwinPhotosPublisherIsolation(source));
});

test("twin photo fetch cannot receive the publisher token", () => {
  const source = workflow("twin-photos.yml").replace(
    "    permissions:\n      contents: read\n    outputs:",
    "    permissions:\n      contents: read\n    env:\n      GH_TOKEN: ${{ github.token }}\n    outputs:",
  );
  assert.throws(() => validateTwinPhotosPublisherIsolation(source), /fetch job cannot receive a GitHub write token/);
});

test("twin photo publisher cannot push before scanning the patch", () => {
  const source = workflow("twin-photos.yml").replace(
    "            dir /patch/twin-photos.patch --no-banner --redact --verbose",
    "            version",
  );
  assert.throws(() => validateTwinPhotosPublisherIsolation(source), /generated patch must be scanned for secrets/);
});

test("autonomy workflow isolates the untrusted maintenance job from repository write credentials", () => {
  const source = workflow("codex-autonomy.yml");
  assert.doesNotThrow(() => validateAutonomyCredentialIsolation(source));
});

test("autonomy maintenance job cannot receive the publisher token", () => {
  const source = workflow("codex-autonomy.yml").replace(
    "    permissions:\n      contents: read\n    outputs:",
    "    permissions:\n      contents: read\n    env:\n      GH_TOKEN: ${{ github.token }}\n    outputs:",
  );
  assert.throws(() => validateAutonomyCredentialIsolation(source), /maintain job cannot receive a GitHub write token/);
});

test("autonomy checkout credentials cannot be persisted", () => {
  const source = workflow("codex-autonomy.yml").replace(
    "          persist-credentials: false",
    "          persist-credentials: true",
  );
  assert.throws(() => validateAutonomyCredentialIsolation(source), /every checkout must disable persisted credentials/);
});

test("autonomy publisher cannot receive the OpenAI key", () => {
  const source = workflow("codex-autonomy.yml").replace(
    "  publish:\n",
    "  publish:\n    env:\n      OPENAI_API_KEY: ${{ secrets.OPENAI_API_KEY }}\n",
  );
  assert.throws(() => validateAutonomyCredentialIsolation(source), /publish job cannot receive the OpenAI key/);
});

test("autonomy publisher cannot push before scanning the generated patch", () => {
  const source = workflow("codex-autonomy.yml").replace(
    "            dir /patch/autonomy.patch --no-banner --redact --verbose",
    "            version",
  );
  assert.throws(() => validateAutonomyCredentialIsolation(source), /generated patch must be scanned for secrets/);
});

test("missing top-level permissions fail closed", () => {
  assert.throws(
    () => validateWorkflowPermissions("new.yml", "name: New\njobs: {}\n"),
    /top-level permissions are missing/,
  );
});

test("unreviewed workflow write permission is rejected", () => {
  const source = "name: New\npermissions:\n  contents: write\njobs: {}\n";
  assert.throws(() => validateWorkflowPermissions("new.yml", source), /unreviewed top-level write/);
});

test("permissions are read from the parsed document at workflow and job level", () => {
  const jobs = (body) => `permissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-latest\n${body}`;
  assert.doesNotThrow(() => validateWorkflowPermissions("new.yml", jobs("    permissions:\n      contents: read\n      issues: none\n")));
  assert.doesNotThrow(() => validateWorkflowPermissions("new.yml", "permissions:\n    contents: read # a comment, another indent\njobs:\n  a:\n    runs-on: x\n"));
  for (const bad of [
    "permissions: write-all\njobs: {}\n",
    "permissions: read-all\njobs: {}\n",
    "permissions: {}\njobs: {}\n",
    "permissions:\njobs: {}\n",
    "permissions:\n  contents: write # a comment\njobs: {}\n",
    "permissions:\n    contents: write\njobs: {}\n",
    "permissions:\n  contents: 'write'\njobs: {}\n",
    "permissions:\n  contents: read\n  actions: admin\njobs: {}\n",
    "permissions:\n  contents: read\n  actions:\n    write\njobs: {}\n",
    "permissions:\n  contents:\n    - read\njobs: {}\n",
    "permissions:\n  contents: read\n",
    jobs("    permissions:\n      contents: write\n"),
    jobs("    permissions:\n        contents: 'write' # a comment\n"),
    jobs("    permissions: write-all\n"),
    jobs("    permissions:\n      contents: ${{ inputs.level }}\n"),
  ]) assert.throws(() => validateWorkflowPermissions("new.yml", bad), /new\.yml/, bad);
  // Право, переглянуте для одного завдання, не поширюється на інше завдання чи інше право.
  const forests = workflow("forests.yml");
  assert.doesNotThrow(() => validateWorkflowPermissions("forests.yml", forests));
  for (const [from, to] of [["      contents: read\n", "      contents: write\n"], ["      contents: write\n", "      contents: write\n      packages: write\n"]]) {
    assert.ok(forests.includes(from));
    assert.throws(() => validateWorkflowPermissions("forests.yml", forests.replace(from, to)), /unreviewed write permission of job/);
  }
});

test("production deploy cannot gain repository write access", () => {
  const source = "name: Deploy\npermissions:\n  contents: write\njobs: {}\n";
  assert.throws(
    () => validateWorkflowPermissions("deploy.yml", source),
    /production workflow token must be contents: read only/,
  );
});

test("dynamically fetched service-role key must be masked", () => {
  const source = [
    'SERVICE_KEY=$(echo "$RESULT" | jq -er \'.[] | select(.name=="service_role") | .api_key\')',
    'echo "service_key=$SERVICE_KEY" >> "$GITHUB_OUTPUT"',
  ].join("\n");
  assert.throws(() => validateSmokeSecretMasking(source), /service-role key is not masked/);
});

test("dynamic smoke-test user JWT must be masked", () => {
  const source = [
    'echo "::add-mask::$ANON_KEY"',
    'echo "::add-mask::$SERVICE_KEY"',
    'SERVICE_KEY=$(echo "$RESULT" | jq -er \'.[] | select(.name=="service_role") | .api_key\')',
    'echo "jwt=$JWT" >> "$GITHUB_OUTPUT"',
  ].join("\n");
  assert.throws(() => validateSmokeSecretMasking(source), /user JWT is not masked/);
});

test("production secrets cannot be inherited by third-party action steps", () => {
  const source = [
    "jobs:",
    "  deploy:",
    "    runs-on: ubuntu-latest",
    "    env:",
    "      TOKEN: ${{ secrets.PRODUCTION_TOKEN }}",
    "    steps:",
    "      - uses: actions/checkout@v4",
  ].join("\n");
  assert.throws(() => validateProductionSecretScope("deploy.yml", source), /exposed at job scope/);
});

test("workflow-level secrets cannot be inherited by every data job", () => {
  const source = [
    "env:",
    "  TOKEN: ${{ secrets.DATA_TOKEN }}",
    "jobs:",
    "  validate:",
    "    runs-on: ubuntu-latest",
  ].join("\n");
  assert.throws(() => validateProductionSecretScope("forests.yml", source), /exposed at workflow scope/);
});

test("heavy data builds must not run for pull requests", () => {
  const source = [
    "jobs:",
    "  build:",
    "    if: github.actor != 'dependabot[bot]'",
    "    permissions:",
    "      contents: read",
  ].join("\n");
  assert.throws(
    () => validateDataWorkflowSafety("forests.yml", source),
    /heavy data job must not run for pull requests/,
  );
});

test("heavy data jobs cannot retain release write permission", () => {
  const source = [
    "jobs:",
    "  map:",
    "    if: github.event_name != 'pull_request'",
    "    permissions:",
    "      contents: write",
    "    steps:",
    "      - run: python -m py_compile scripts/forest_type/s2_leaf_type.py scripts/forest_type/zonal.py",
    "      - run: 'name: ci-forest-type-validation'",
  ].join("\n");
  assert.throws(
    () => validateDataWorkflowSafety("forest-type-pilot.yml", source),
    /heavy data job must be read-only.*cannot publish directly/s,
  );
});

test("wave alerts must use the guarded runner", () => {
  const source = [
    "  alerts:",
    "    permissions:",
    "      contents: read",
    "      id-token: write",
    "SUPABASE_PROJECT_ID: ${{ secrets.SUPABASE_PROJECT_ID }}",
    "run: curl https://example.test",
  ].join("\n");
  assert.throws(() => validateWaveAlertWorkflow(source), /guarded runner script is not used/);
});

test("wave alerts must request a job-scoped OIDC token", () => {
  const source = [
    "jobs:",
    "  alerts:",
    "    permissions:",
    "      contents: read",
    "SUPABASE_PROJECT_ID: ${{ secrets.SUPABASE_PROJECT_ID }}",
    "run: node scripts/ci/run-wave-alerts.mjs",
  ].join("\n");
  assert.throws(() => validateWaveAlertWorkflow(source), /must request an OIDC token/);
});

test("wave alerts cannot inherit the Supabase management token", () => {
  const source = [
    "jobs:",
    "  alerts:",
    "    permissions:",
    "      contents: read",
    "      id-token: write",
    "SUPABASE_PROJECT_ID: ${{ secrets.SUPABASE_PROJECT_ID }}",
    "SUPABASE_ACCESS_TOKEN: ${{ secrets.SUPABASE_ACCESS_TOKEN }}",
    "run: node scripts/ci/run-wave-alerts.mjs",
  ].join("\n");
  assert.throws(() => validateWaveAlertWorkflow(source), /management token must not be exposed/);
});

test("wave alerts cannot mint an OIDC token from a manually selected non-main ref", () => {
  const source = workflow("wave-alerts.yml").replace(
    "    if: github.ref == 'refs/heads/main'",
    "    if: github.ref != ''",
  );
  assert.throws(() => validateWaveAlertWorkflow(source), /OIDC job must be limited to main/);
});

test("wave alerts checkout cannot persist the repository credential", () => {
  const source = workflow("wave-alerts.yml").replace(
    "          persist-credentials: false",
    "          persist-credentials: true",
  );
  assert.throws(() => validateWaveAlertWorkflow(source), /checkout cannot persist/);
});

test("test workflow runs all shifted Deno clocks in a non-blocking unit step", () => {
  const source = workflow("test.yml");
  assert.doesNotThrow(() => validateShiftedClockDeno(source));
});

test("shifted-clock Deno diagnostics cannot become blocking", () => {
  const source = workflow("test.yml").replace(
    "      - name: Shifted-clock Deno tests (non-blocking)\n        continue-on-error: true",
    "      - name: Shifted-clock Deno tests (non-blocking)\n        continue-on-error: false",
  );
  assert.throws(() => validateShiftedClockDeno(source), /must be non-blocking/);
});

test("shifted-clock Deno diagnostics retain every audited offset", () => {
  const source = workflow("test.yml").replace("+193d", "+194d");
  assert.throws(() => validateShiftedClockDeno(source), /must cover \+18d, \+42d and \+193d/);
});

test("one shifted-clock failure cannot skip the remaining offsets", () => {
  const source = workflow("test.yml").replace(
    'if faketime -f "$offset" deno test $DENO_FLAGS --no-check',
    'faketime -f "$offset" deno test $DENO_FLAGS --no-check',
  );
  assert.throws(() => validateShiftedClockDeno(source), /without stopping early/);
});

test("workflow artifact actions stay on the validated Node 24 majors", () => {
  const source = [
    "      - uses: actions/upload-artifact@v7",
    "      - uses: actions/download-artifact@v8",
  ].join("\n");
  assert.doesNotThrow(() => validateArtifactActionMajors("valid.yml", source));
});

test("legacy upload-artifact majors are rejected", () => {
  const source = "      - uses: actions/upload-artifact@v4";
  assert.throws(() => validateArtifactActionMajors("legacy.yml", source), /upload-artifact must use v7, found v4/);
});

test("legacy download-artifact majors are rejected", () => {
  const source = "      - uses: actions/download-artifact@v4";
  assert.throws(() => validateArtifactActionMajors("legacy.yml", source), /download-artifact must use v8, found v4/);
});

test("release actions stay on the validated Node 24 major", () => {
  assert.doesNotThrow(() =>
    validateReleaseActionMajor("android.yml", "      - uses: softprops/action-gh-release@v3"),
  );
});

test("legacy release action majors are rejected", () => {
  assert.throws(
    () => validateReleaseActionMajor("android.yml", "      - uses: softprops/action-gh-release@v2"),
    /softprops\/action-gh-release must use v3, found v2/,
  );
});

test("Deno setup actions stay on the reviewed Node 24 major", () => {
  assert.doesNotThrow(() =>
    validateSetupDenoActionMajor("test.yml", "      - uses: denoland/setup-deno@v2"),
  );
});

test("legacy Deno setup action majors are rejected", () => {
  assert.throws(
    () => validateSetupDenoActionMajor("legacy.yml", "      - uses: denoland/setup-deno@v1"),
    /denoland\/setup-deno must use v2, found v1/,
  );
});

test("workflow checkout actions stay on the validated Node 24 major", () => {
  assert.doesNotThrow(() => validateCheckoutActionMajor("valid.yml", "      - uses: actions/checkout@v7"));
});

test("legacy checkout majors are rejected", () => {
  assert.throws(
    () => validateCheckoutActionMajor("legacy.yml", "      - uses: actions/checkout@v4"),
    /actions\/checkout must use v7, found v4/,
  );
});

test("workflow cache actions stay on the validated Node 24 major", () => {
  const source = [
    "      - uses: actions/cache@v6",
    "      - uses: actions/cache/restore@v6",
  ].join("\n");
  assert.doesNotThrow(() => validateCacheActionMajors("valid.yml", source));
});

test("legacy cache majors are rejected", () => {
  assert.throws(
    () => validateCacheActionMajors("legacy.yml", "      - uses: actions/cache@v4"),
    /actions\/cache must use v6, found v4/,
  );
});

test("legacy restore-only cache majors are rejected", () => {
  assert.throws(
    () => validateCacheActionMajors("legacy.yml", "      - uses: actions/cache\/restore@v4"),
    /actions\/cache\/restore must use v6, found v4/,
  );
});

test("workflow setup-python actions stay on the validated Node 24 major", () => {
  assert.doesNotThrow(() => validateSetupPythonActionMajor("valid.yml", "      - uses: actions/setup-python@v7"));
});

test("legacy setup-python majors are rejected", () => {
  assert.throws(
    () => validateSetupPythonActionMajor("legacy.yml", "      - uses: actions/setup-python@v5"),
    /actions\/setup-python must use v7, found v5/,
  );
});

test("previous cache and setup-python majors are rejected after upgrade", () => {
  assert.throws(() => validateCacheActionMajors("previous.yml", "      - uses: actions/cache@v5"), /must use v6, found v5/);
  assert.throws(() => validateCacheActionMajors("previous.yml", "      - uses: actions/cache/restore@v5"), /must use v6, found v5/);
  assert.throws(() => validateSetupPythonActionMajor("previous.yml", "      - uses: actions/setup-python@v6"), /must use v7, found v6/);
});

test("active workflow setup-node actions stay on the validated Node 24 major", () => {
  assert.doesNotThrow(() => validateSetupNodeActionMajor("test.yml", "      - uses: actions/setup-node@v6"));
});

test("legacy setup-node majors are rejected in active workflows", () => {
  assert.throws(
    () => validateSetupNodeActionMajor("test.yml", "      - uses: actions/setup-node@v4"),
    /actions\/setup-node must use v6, found v4/,
  );
});

test("legacy setup-node is rejected in the owner-authorized autonomy workflow", () => {
  assert.throws(
    () => validateSetupNodeActionMajor("codex-autonomy.yml", "      - uses: actions/setup-node@v4"),
    /actions\/setup-node must use v6, found v4/,
  );
});

test("workflow setup-java actions stay on the validated Node 24 major", () => {
  assert.doesNotThrow(() => validateSetupJavaActionMajor("valid.yml", "      - uses: actions/setup-java@v6"));
});

test("legacy setup-java majors are rejected", () => {
  assert.throws(
    () => validateSetupJavaActionMajor("legacy.yml", "      - uses: actions/setup-java@v5"),
    /actions\/setup-java must use v6, found v5/,
  );
});

test("Supabase CLI actions use the reviewed action major and fixed CLI", () => {
  const source = [
    "      - uses: supabase/setup-cli@v3",
    "        with:",
    "          version: 2.1.4",
  ].join("\n");
  assert.doesNotThrow(() => validateSupabaseSetupCliAction("valid.yml", source));
});

test("tests use the CLI that knows the production Postgres, the deploy keeps its own", () => {
  const step = (version) => `      - uses: supabase/setup-cli@v3\n        with:\n          version: ${version}`;
  for (const name of ["test.yml", "integration.yml"]) {
    assert.doesNotThrow(() => validateSupabaseSetupCliAction(name, step("2.122.1")));
    assert.throws(() => validateSupabaseSetupCliAction(name, step("2.1.4")), /CLI 2\.122\.1 pin/);
  }
  assert.throws(() => validateSupabaseSetupCliAction("deploy.yml", step("2.122.1")), /CLI 2\.1\.4 pin/);
});

test("Supabase CLI actions accept an equivalent quoted fixed CLI pin", () => {
  for (const version of ['"2.1.4"', "'2.1.4'"]) {
    const source = [
      "      - uses: supabase/setup-cli@v3",
      "        with:",
      `          version: ${version}`,
    ].join("\n");
    assert.doesNotThrow(() => validateSupabaseSetupCliAction("quoted.yml", source));
  }
});

test("Supabase CLI guard supports steps whose name precedes uses", () => {
  const source = [
    "      - name: Install Supabase CLI",
    "        uses: supabase/setup-cli@v3",
    "        with:",
    "          version: 2.1.4",
  ].join("\n");
  assert.doesNotThrow(() => validateSupabaseSetupCliAction("named.yml", source));
});

test("Supabase CLI pin cannot be inherited from a following id-first step", () => {
  const source = [
    "      - uses: supabase/setup-cli@v3",
    "      - id: other",
    "        uses: some/action@v1",
    "        with:",
    "          version: 2.1.4",
  ].join("\n");
  assert.throws(
    () => validateSupabaseSetupCliAction("missing-pin.yml", source),
    /must keep the reviewed CLI 2\.1\.4 pin/,
  );
});

test("Supabase CLI pin must be declared under the action with block", () => {
  const source = [
    "      - uses: supabase/setup-cli@v3",
    "        env:",
    "          version: 2.1.4",
  ].join("\n");
  assert.throws(
    () => validateSupabaseSetupCliAction("wrong-property.yml", source),
    /must keep the reviewed CLI 2\.1\.4 pin/,
  );
});

test("legacy Supabase setup action majors are rejected", () => {
  const source = [
    "      - uses: supabase/setup-cli@v1",
    "        with:",
    "          version: 2.1.4",
  ].join("\n");
  assert.throws(
    () => validateSupabaseSetupCliAction("legacy.yml", source),
    /supabase\/setup-cli must use v3, found v1/,
  );
});

test("Supabase CLI v3 cannot replace the reviewed v2 CLI pin implicitly", () => {
  const source = [
    "      - uses: supabase/setup-cli@v3",
    "        with:",
    "          version: v3.stable",
  ].join("\n");
  assert.throws(
    () => validateSupabaseSetupCliAction("floating.yml", source),
    /must keep the reviewed CLI 2\.1\.4 pin/,
  );
});

const validBasemapToolchain = [
  "  PT_JAR_VERSION: v0.11.1",
  "  PT_JAR_SHA256: ab583af53394d7e0218b8af209e9beb94138e64089f4cac5d087aac8b56e2d81",
  "      - uses: actions/setup-java@v6",
  "        with:",
  "          java-version: '25'",
  '          curl -o planetiler.jar "https://github.com/onthegomap/planetiler/releases/download/${PT_JAR_VERSION}/planetiler.jar"',
  '          echo "$PT_JAR_SHA256  planetiler.jar" | sha256sum --check --strict',
  "          java -jar planetiler.jar --version",
  "          key: planetiler-sources-${{ env.PT_JAR_VERSION }}-${{ steps.week.outputs.week }}",
].join("\n");

test("basemap rejects an incompatible Java runtime", () => {
  const source = validBasemapToolchain.replace("java-version: '25'", "java-version: '21'");
  assert.throws(() => validateBasemapToolchain(source), /Planetiler requires Java 25/);
});

test("basemap rejects a floating Planetiler download", () => {
  const source = validBasemapToolchain.replace(
    "releases/download/${PT_JAR_VERSION}/planetiler.jar",
    "releases/latest/download/planetiler.jar",
  );
  assert.throws(
    () => validateBasemapToolchain(source),
    /download must use the pinned release tag.*floating Planetiler latest release is forbidden/s,
  );
});

test("basemap rejects PLANETILER_* env names (Planetiler reads them as options)", () => {
  const source = validBasemapToolchain.replace("  PT_JAR_VERSION: v0.11.1", "  PT_JAR_VERSION: v0.11.1\n  PLANETILER_VERSION: v0.11.1");
  assert.throws(() => validateBasemapToolchain(source), /PLANETILER_\* env names/);
});

test("basemap requires Planetiler checksum verification", () => {
  const source = validBasemapToolchain.replace("sha256sum --check --strict", "sha256sum");
  assert.throws(() => validateBasemapToolchain(source), /checksum verification is missing/);
});

test("basemap source cache follows the pinned Planetiler version", () => {
  const source = validBasemapToolchain.replace(
    "key: planetiler-sources-${{ env.PT_JAR_VERSION }}-${{ steps.week.outputs.week }}",
    "key: planetiler-sources-${{ steps.week.outputs.week }}",
  );
  assert.throws(() => validateBasemapToolchain(source), /source cache must include the pinned version/);
});

test("secret scan does not leave checkout credentials in the scanned worktree", () => {
  const source = workflow("security.yml");
  assert.doesNotThrow(() => validateSecurityScanCheckout(source));
  assert.throws(
    () => validateSecurityScanCheckout(source.replace("persist-credentials: false", "persist-credentials: true")),
    /Gitleaks checkout must not persist/,
  );
});

test("every action uses its reviewed immutable pin with the version next to it", () => {
  const source = readFileSync(resolve(root, ".github/workflows/android.yml"), "utf8");
  assert.doesNotThrow(() => validateActionPins("android.yml", source));
  const checkout = /actions\/checkout@[0-9a-f]{40} # v7/;
  assert.match(source, checkout);
  for (const ref of ["v7", "main", "a".repeat(40) + " # v7", "3d3c42e5aac5ba805825da76410c181273ba90b1", "3d3c42e5aac5ba805825da76410c181273ba90b1 # v6"]) {
    assert.throws(
      () => validateActionPins("android.yml", source.replace(checkout, `actions/checkout@${ref}`)),
      /actions\/checkout@.* must use its reviewed immutable pin/,
      ref,
    );
  }
  for (const line of ["      - uses: example/unreviewed@v1", "        uses: 'example/unreviewed@v1'", '      - "uses": example/unreviewed@v1', "      - uses: docker://alpine:3"]) {
    assert.throws(() => validateActionPins("x.yml", `${source}\n${line}\n`), /unreviewed action/, line);
  }
  assert.doesNotThrow(() => validateActionPins("x.yml", "steps:\n  - uses: ./.github/actions/supabase-public-config\n  # uses: comment\n"));
  // YAML приймає й інші записи того самого ключа — перевірка їх не пропускає мовчки.
  for (const line of ["      - { uses: example/unreviewed@v1 }", '      - {name: a, "uses": example/unreviewed@v1}', "      - ? uses", "      - !!str uses: example/unreviewed@v1", "      - &a uses: example/unreviewed@v1", '      - "\\x75ses": example/unreviewed@v1', "    steps: [{uses: example/unreviewed@v1}]"]) {
    assert.throws(() => validateActionPins("x.yml", `${source}\n${line}\n`), /plain "uses:" line/, line);
  }
});

test("Python packages in workflows have exact versions", () => {
  assert.doesNotThrow(() =>
    validatePythonPins("x.yml", 'pip install --index-url https://example.test/cpu torch==2.1.0 \\\n  numpy==1.2.3\npip install -q -r a/requirements.txt\n')
  );
  for (const command of ["pip install pillow", "pip install -q rasterio==1.5.2 numpy", 'pip install "numpy<2"', "pip install a==1.0 \\\n  b", "pip3 install a>=1.0"]) {
    assert.throws(() => validatePythonPins("x.yml", command + "\n"), /must have an exact version/, command);
  }
});

test("container images in workflows are pinned by content digest", () => {
  const digest = `@sha256:${"a".repeat(64)}`;
  assert.doesNotThrow(() =>
    validateContainerPins("x.yml", `docker run --rm -v "$PWD:/repo" ghcr.io/a/b:v1${digest} \\\n  detect\n      image: postgres:15.8${digest}\n`)
  );
  for (const line of ["docker run --rm alpine:3 true", 'docker run --rm -v "$PWD:/w" \\\n  ghcr.io/a/b:v1 detect', "docker pull python", "      image: postgres:15", "    container: node:22",
    // хеш стоїть, але не в образу
    `docker run --rm alpine:3 echo x:1${digest}`, `docker run -e A=x:1${digest} alpine:3`, `docker run --unknown x:1${digest} alpine:3`, "docker container run alpine:3", "docker  run alpine:3", `docker run a${digest.slice(0, -1)}`]) {
    assert.throws(() => validateContainerPins("x.yml", `${line}\n`), /pinned by sha256 digest/, line);
  }
});

test("workflow container rules read the parsed document", () => {
  const digest = `@sha256:${"a".repeat(64)}`;
  const step = (run) => `jobs:\n  a:\n    steps:\n      - run: |\n          ${run}\n`;
  for (const ok of [
    `jobs:\n  a:\n    container: node:22${digest}\n    services:\n      db:\n        image: postgres:15.8${digest}\n`,
    `jobs:\n  a:\n    container:\n      image: node:22${digest}\n`,
    "defaults:\n  run:\n    shell: bash\n",
    step(`docker run --rm ghcr.io/a/b:v1${digest} detect`),
    step("docker version"),
    step("# docker run alpine:3\n          ls docker/files"),
  ]) assert.doesNotThrow(() => validateContainerStructure("x.yml", ok), ok);
  for (const bad of [
    "jobs:\n  a:\n    container: node:22\n",
    "jobs:\n  a:\n    container:\n      image: >-\n        node:22\n",
    "jobs:\n  a:\n    container: ${{ matrix.image }}\n",
    step("docker run alpine:3"),
    step("docker --context default run alpine:3"),
    step(`docker --log-level error pull a:1${digest}`),
    step("docker build ."),
    step("docker compose up"),
    step("podman run alpine:3"),
    step("do'ck'er run alpine:3"),
    step("doc\\ker pull alpine:3"),
    step('sudo -E "docker" run alpine:3'),
    step("timeout 5 /usr/bin/docker run alpine:3"),
    step(`X="$(docker run alpine:3)"`),
    step("bash -c 'true; docker run alpine:3'"),
    step("bash -euo pipefail -c 'docker run alpine:3'"),
    step("bash -ce 'docker run alpine:3'"),
    step("bash -c -o pipefail 'docker run alpine:3'"),
    step("timeout 60 bash -c 'docker run alpine:3'"),
    step("sudo -u runner sh -c 'docker pull alpine:3'"),
    step("find . -exec sh -c 'docker run alpine:3' \\;"),
    step("env -S 'docker run alpine:3'"),
    step("timeout 5 env -S 'docker run alpine:3'"),
    step("nice 'docker run alpine:3'"),
    step(`docker run -e "A b:1${digest}" alpine:3`),
    'jobs:\n  a:\n    steps:\n      - run: "docker run alpine:3"\n',
  ]) assert.throws(() => validateContainerStructure("x.yml", bad), /pinned by sha256 digest/, bad);
  // Команду, назви якої не видно з тексту, переглянути неможливо — лише переписати прямо.
  for (const unclear of [
    "$TOOL run alpine:3", '"${TOOL}" run alpine:3', "X=1 $TOOL run alpine:3", "if $TOOL run alpine:3; then true; fi", "timeout 5 $TOOL run alpine:3",
    "/usr/bin/dock?r run alpine:3", 'eval "$SCRIPT"', "alias d=docker", "echo x | bash", "bash <(echo x)", "source <(echo x)", 'bash -c "$SCRIPT"', 'bash -ec "$SCRIPT"', 'timeout 5 bash -c "$SCRIPT"', "bash -c", "env -i ls", "env -u A ls", "/usr/bin/env -S 'ls -l'", "env --split-string='docker run alpine:3'", "sudo env -S ls", "`echo docker` run alpine:3", "${{ inputs.command }}",
  ]) assert.throws(() => validateContainerStructure("x.yml", step(unclear)), /write the command plainly/, unclear);
  for (const plain of [
    '"$RUNNER_TEMP/venv/bin/pip" --version', 'if [[ "$A" == b && "$C" =~ $D ]]; then echo "$E"; fi', "case \"$A\" in\n            b|c) echo 1 ;;\n            *) echo 2 ;;\n          esac",
    'ITEMS=("$A" b)\n          for x in "${ITEMS[@]}"; do echo "$x"; done', "echo $((A + 1)) | jq -r '.[] | select(.a)'", "bash scripts/ci/check.sh", "env A=1 B=2 ls", "timeout 60 bash scripts/ci/check.sh", "bash -eu -c 'ls -l'", `timeout 9 bash -ec 'docker run --rm a/b:1${digest} x'`, "set -euo pipefail", '# $TOOL\n          test "$A" = "$B" || exit 1',
  ]) assert.doesNotThrow(() => validateContainerStructure("x.yml", step(plain)), plain);
  assert.throws(() => validateContainerStructure("x.yml", "jobs:\n  a:\n    steps:\n      - run: echo\n        shell: docker run alpine:3 {0}\n"), /shell must be a standard one/);
});

test("workflows use only the plain YAML that the line rules can read", () => {
  assert.doesNotThrow(() => parsePlainYaml("x.yml", "on:\n  push:\n    branches: [main]\nenv: {}\n"));
  for (const bad of ["a: {b: c}\n", '"a": b\n', "? a\n: b\n", "a: &x b\n", "a: &x b\nc: *x\n", "a: !x b\n", "a: !!str b\n", "a: !!map\n  b: c\n", "a: 1\na: 2\n", "a: [b\n", "- a\n", "base: &b\n  x: 1\nc:\n  <<: *b\n", '? "multi\n  line"\n: b\n']) {
    assert.throws(() => parsePlainYaml("x.yml", bad), /x\.yml: /, bad);
  }
});

test("server code imports only exact npm: and jsr: versions", () => {
  assert.doesNotThrow(() =>
    validateRemoteImports("x.ts", 'import a from "npm:@scope/a@1.2.3";\nimport b from "npm:b@12.7.0/app";\nimport c from "jsr:@std/c@1.0.32/parse-args";\nimport d from "npm:d@3.0.0-beta.5";\nimport e from "../e.ts";')
  );
  for (const specifier of ["npm:zod@3", "npm:zod", "jsr:@std/assert", "npm:a@^1.2.3", "https://deno.land/std@0.208.0/assert/mod.ts", "https://esm.sh/a@1.2.3"]) {
    assert.throws(() => validateRemoteImports("x.ts", `import x from "${specifier}";`), /must be an exact npm: or jsr: version/, specifier);
    assert.throws(() => validateRemoteImports("x.ts", `const x = await import('${specifier}');`), /must be an exact npm: or jsr: version/, specifier);
  }
});

test("generated patch publishers stage only and validate the isolated index before commit", () => {
  for (const [file, validate, mode] of [
    ["codex-autonomy.yml", validateAutonomyCredentialIsolation, "autonomy"],
    ["twin-photos.yml", validateTwinPhotosPublisherIsolation, "photos"],
  ]) {
    const source = workflow(file);
    assert.match(source, /git apply --cached --binary/);
    assert.match(source, new RegExp('node scripts/ci/check-generated-patch\\.mjs ' + mode + ' "\\$GITHUB_SHA"'));
    assert.doesNotThrow(() => validate(source));
    assert.throws(() => validate(source.replace("git apply --cached --binary", "git apply --index --binary")));
    assert.throws(() => validate(source.replace("node scripts/ci/check-generated-patch.mjs", "node scripts/ci/skip-check.mjs")));
  }
});

test("generated publication scope accepts actual staged photo data without changing the checkout", async () => {
  const { mkdtempSync, mkdirSync, writeFileSync, rmSync, symlinkSync } = await import("node:fs");
  const { tmpdir } = await import("node:os");
  const { execFileSync } = await import("node:child_process");
  const { validateIndex } = await import("./check-generated-patch.mjs");
  const repo = mkdtempSync(resolve(tmpdir(), "mr-publication-"));
  const git = (...args) => execFileSync("git", args, { cwd: repo, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
  try {
    git("init", "-q");
    git("config", "user.name", "Fixture");
    git("config", "user.email", "fixture@example.invalid");
    writeFileSync(resolve(repo, "mushroom_catalog.json"), "{}\n");
    writeFileSync(resolve(repo, "README.md"), "fixture\n");
    git("add", ".");
    git("commit", "-qm", "fixture");
    const base = git("rev-parse", "HEAD").trim();
    const raw = () => git("diff", "--cached", "--raw", "-z", "--no-renames", "--no-ext-diff", base, "--");
    writeFileSync(resolve(repo, "mushroom_catalog.json"), '{"a":1}\n');
    git("add", "mushroom_catalog.json");
    mkdirSync(resolve(repo, "фото двійників (webp)/Зразок"), { recursive: true });
    writeFileSync(resolve(repo, "фото двійників (webp)/Зразок/large.webp"), Buffer.from([0, 1, 2, 255]));
    writeFileSync(resolve(repo, "фото двійників (webp)/Зразок/ліцензія.txt"), "synthetic");
    git("add", ".");
    const patch = git("diff", "--cached", "--binary", "--full-index", base);
    assert.doesNotThrow(() => validateIndex("photos", raw()));
    git("reset", "--hard", base);
    writeFileSync(resolve(repo, "candidate.patch"), patch);
    git("apply", "--cached", "--binary", "candidate.patch");
    assert.equal(readFileSync(resolve(repo, "mushroom_catalog.json"), "utf8"), "{}\n");
    assert.doesNotThrow(() => validateIndex("photos", raw()));
    writeFileSync(resolve(repo, "README.md"), "review only\n");
    git("add", "README.md");
    assert.throws(() => validateIndex("photos", raw()), /manual|outside reviewed/);
    assert.doesNotThrow(() => validateIndex("autonomy", raw()));
    git("reset", "--hard", base);
    mkdirSync(resolve(repo, ".github/workflows"), { recursive: true });
    writeFileSync(resolve(repo, ".github/workflows/check.yml"), "name: fixture\n");
    git("add", ".github");
    assert.throws(() => validateIndex("autonomy", raw()), /manual policy review/);
    git("reset", "--hard", base);
    symlinkSync("README.md", resolve(repo, "synthetic-link"));
    git("add", "synthetic-link");
    assert.throws(() => validateIndex("autonomy", raw()), /file type or path/);
  } finally {
    rmSync(repo, { recursive: true, force: true });
  }
});

test("all checkouts explicitly avoid retaining repository credentials", async () => {
  const { validateCheckoutCredentialIsolation } = await import("./check-workflow-permissions.mjs");
  for (const file of ["test.yml", "integration.yml", "trails.yml", "forests.yml", "forest-type-pilot.yml"]) {
    assert.doesNotThrow(() => validateCheckoutCredentialIsolation(file, workflow(file)));
  }
  assert.throws(() => validateCheckoutCredentialIsolation("fixture.yml", "      - uses: actions/checkout@v7\n      - uses: other/action@v1\n        with:\n          persist-credentials: false\n"));
  assert.throws(() => validateCheckoutCredentialIsolation("fixture.yml", "      - uses: actions/checkout@v7\n        env:\n          persist-credentials: false\n"));
});
