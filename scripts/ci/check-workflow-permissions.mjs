import { readFileSync, readdirSync } from "node:fs";
import { basename, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { isMap, isScalar, isSeq, Lexer, parseDocument, visit } from "yaml";

const REVIEWED_TOP_LEVEL_WRITE = new Map();

const DATA_WORKFLOWS = new Set([
  "basemap.yml",
  "catalog.yml",
  "forest-type-pilot.yml",
  "forests.yml",
  "trails.yml",
]);

const DATA_PUBLISHERS = new Map([
  ["basemap.yml", "build"],
  ["catalog.yml", "photos"],
  ["trails.yml", "build"],
]);

const MAIN_GATED_DATA_JOBS = new Map([
  ["basemap.yml", ["regions", "extract", "build", "publish"]],
  ["catalog.yml", ["publish"]],
  ["forest-type-pilot.yml", ["regions", "map", "publish"]],
  ["forests.yml", ["build", "publish"]],
  ["trails.yml", ["build", "publish"]],
]);

const PRIVILEGED_MAIN_JOBS = new Map([
  ["admin-reset-analysis-limit.yml", "reset"],
  ["android-store.yml", "build-store"],
  ["deploy.yml", "deploy"],
  ["season-replay.yml", "replay"],
  ["smoke-test.yml", "smoke"],
]);

function expect(errors, condition, message) {
  if (!condition) errors.push(message);
}

/** Права на запис окремих завдань — лише ці; нове завдання чи нове право додають сюди свідомо. */
const REVIEWED_JOB_WRITES = new Map([
  ["ai-model.yml/publish", ["contents"]],
  ["android.yml/publish", ["contents"]],
  ["basemap.yml/publish", ["contents"]],
  ["catalog.yml/publish", ["contents"]],
  ["codex-autonomy.yml/publish", ["contents", "pull-requests"]],
  ["forest-type-pilot.yml/publish", ["contents"]],
  ["forests.yml/publish", ["contents"]],
  ["trails.yml/publish", ["contents"]],
  ["twin-photos.yml/publish", ["contents"]],
  ["wave-alerts.yml/alerts", ["id-token"]],
]);

/** Права, прочитані як YAML: лише перелік «право: read | write | none». Усе інше — відмова, а не пропуск. */
function permissionEntries(where, node) {
  if (!isMap(node)) throw new Error(`${where}: permissions must be an explicit mapping`);
  return new Map(node.items.map(({ key, value }) => {
    const level = isScalar(value) ? value.value : undefined;
    if (!/^[a-z-]+$/.test(String(key.value)) || !["read", "write", "none"].includes(level)) {
      throw new Error(`${where}: permission ${key.value} must be exactly read, write or none`);
    }
    return [String(key.value), level];
  }));
}

export function parseTopLevelPermissions(source, name = "workflow") {
  const doc = parsePlainYaml(name, source);
  return doc.has("permissions") ? permissionEntries(name, doc.get("permissions", true)) : null;
}

/** Завдання процесу з власними правами: [назва, права]. */
function jobPermissions(name, source) {
  const jobs = parsePlainYaml(name, source).get("jobs", true);
  if (!isMap(jobs)) throw new Error(`${name}: jobs must be a mapping`);
  return jobs.items.flatMap(({ key, value }) =>
    isMap(value) && value.has("permissions") ? [[String(key.value), permissionEntries(`${name}/${key.value}`, value.get("permissions", true))]] : []
  );
}

export function validateNativeBundleIsolation(source) {
  const errors = [];
  const permissions = parseTopLevelPermissions(source, "android-native-bundle.yml");
  const events = parsePlainYaml("android-native-bundle.yml", source).get("on", true);
  expect(errors, permissions?.size === 1 && permissions?.get("contents") === "read",
    "android-native-bundle.yml: requires contents: read only");
  expect(errors, isMap(events) && events.items.length === 1 && events.has("pull_request"),
    "android-native-bundle.yml: must be PR-only");
  expect(errors, !/\bsecrets\s*(?:\.|\[)|\bsecrets\s*:/i.test(source),
    "android-native-bundle.yml: no production credentials");
  expect(errors, !/\b(?:softprops\/action-gh-release|upload-google-play|r0adkll\/upload-google-play|actions\/upload-artifact)\b/.test(source),
    "android-native-bundle.yml: must not publish or upload artifacts");
  expect(errors, source.includes("ORG_GRADLE_PROJECT_requireReleaseSigning: 'false'") &&
    source.includes("flutter build appbundle --release --no-pub") &&
    /^\s+bash \.\.\/scripts\/ci\/check-android-bundle-pages\.sh build\/app\/outputs\/bundle\/release\/app-release\.aab\s*$/m.test(source) &&
    /^\s+python \.\.\/scripts\/ci\/check-billing-bundle\.py --test-apk build\/app\/outputs\/bundle\/release\/app-release\.aab\s*$/m.test(source),
    "android-native-bundle.yml: requires isolated test build and both artifact gates");
  expect(errors, jobPermissions("android-native-bundle.yml", source).length === 0,
    "android-native-bundle.yml: job-level permission overrides are forbidden");
  expect(errors, !/^\s+environment\s*:/m.test(source) && source.includes("persist-credentials: false"),
    "android-native-bundle.yml: no deployment environment or persisted checkout credential");
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateWorkflowPermissions(name, source) {
  const errors = [];
  const permissions = parseTopLevelPermissions(source, name);
  expect(errors, permissions != null, `${name}: top-level permissions are missing`);
  if (!permissions) throw new Error(errors.join("\n"));
  expect(errors, permissions.size > 0, `${name}: top-level permissions must be an explicit mapping`);

  const writes = new Set([...permissions].filter(([, value]) => value === "write").map(([key]) => key));
  const reviewedWrites = REVIEWED_TOP_LEVEL_WRITE.get(name) ?? new Set();
  for (const permission of writes) {
    expect(errors, reviewedWrites.has(permission), `${name}: unreviewed top-level write permission: ${permission}`);
  }

  for (const [job, granted] of jobPermissions(name, source)) {
    const reviewed = REVIEWED_JOB_WRITES.get(`${name}/${job}`) ?? [];
    for (const [permission, level] of granted) {
      expect(errors, level !== "write" || reviewed.includes(permission), `${name}: unreviewed write permission of job ${job}: ${permission}`);
    }
  }

  if (name === "deploy.yml" || name === "smoke-test.yml") {
    expect(
      errors,
      permissions.size === 1 && permissions.get("contents") === "read",
      `${name}: production workflow token must be contents: read only`,
    );
  }

  if (errors.length) throw new Error(errors.join("\n"));
  return { writes: [...writes].sort() };
}

export function validateSmokeSecretMasking(source) {
  const errors = [];
  expect(errors, source.includes('echo "::add-mask::$ANON_KEY"'), "smoke-test.yml: anonymous key is not masked");
  expect(errors, source.includes('echo "::add-mask::$SERVICE_KEY"'), "smoke-test.yml: service-role key is not masked");
  expect(errors, source.includes('echo "::add-mask::$JWT"'), "smoke-test.yml: user JWT is not masked");
  expect(errors, /jq -er[^\n]+name=="service_role"/.test(source), "smoke-test.yml: service-role key extraction is not fail-closed");
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateProductionSecretScope(name, source) {
  const lines = source.split(/\r?\n/);
  const errors = [];
  for (let index = 0; index < lines.length; index += 1) {
    if (/^env:\s*$/.test(lines[index])) {
      const block = [];
      for (let offset = index + 1; offset < lines.length; offset += 1) {
        if (lines[offset].trim() && !/^\s/.test(lines[offset])) break;
        block.push(lines[offset]);
      }
      expect(errors, !block.some((line) => line.includes("secrets.")), `${name}: secrets are exposed at workflow scope`);
    }
    if (!/^ {4}env:\s*$/.test(lines[index])) continue;
    const block = [];
    for (let offset = index + 1; offset < lines.length; offset += 1) {
      if (lines[offset].trim() && lines[offset].search(/\S/) <= 4) break;
      block.push(lines[offset]);
    }
    expect(errors, !block.some((line) => line.includes("secrets.")), `${name}: production secrets are exposed at job scope`);
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

function jobBlock(source, jobName) {
  const lines = source.split(/\r?\n/);
  const start = lines.findIndex((line) => line === `  ${jobName}:`);
  if (start < 0) return "";
  const end = lines.findIndex((line, index) => index > start && /^ {2}[a-zA-Z0-9_-]+:\s*$/.test(line));
  return lines.slice(start, end < 0 ? undefined : end).join("\n");
}

export function validatePrivilegedWorkflowRefIsolation(name, source) {
  const jobName = PRIVILEGED_MAIN_JOBS.get(name);
  if (!jobName) throw new Error(`${name}: privileged workflow policy is not configured`);

  const errors = [];
  const block = jobBlock(source, jobName);
  expect(errors, block.length > 0, `${name}: ${jobName} job is missing`);
  expect(
    errors,
    block.includes("github.ref == 'refs/heads/main'"),
    `${name}: ${jobName} job must be limited to main before production credentials are available`,
  );
  if (block.includes("actions/checkout")) {
    expect(
      errors,
      block.includes("persist-credentials: false"),
      `${name}: ${jobName} checkout cannot persist the repository credential`,
    );
  }

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateAutonomyCredentialIsolation(source) {
  const errors = [];
  const maintain = jobBlock(source, "maintain");
  const publish = jobBlock(source, "publish");

  expect(errors, maintain.length > 0, "codex-autonomy.yml: maintain job is missing");
  expect(errors, publish.length > 0, "codex-autonomy.yml: isolated publish job is missing");
  expect(errors, maintain.includes("permissions:\n      contents: read"), "codex-autonomy.yml: maintain job must be read-only");
  expect(errors, !maintain.includes("contents: write"), "codex-autonomy.yml: maintain job cannot write repository contents");
  expect(errors, !maintain.includes("pull-requests: write"), "codex-autonomy.yml: maintain job cannot write pull requests");
  expect(errors, !maintain.includes("GH_TOKEN"), "codex-autonomy.yml: maintain job cannot receive a GitHub write token");
  expect(errors, !maintain.includes("github.token"), "codex-autonomy.yml: maintain job cannot receive github.token");
  expect(errors, !publish.includes("OPENAI_API_KEY"), "codex-autonomy.yml: publish job cannot receive the OpenAI key");
  expect(errors, publish.includes("needs: maintain"), "codex-autonomy.yml: publish job must depend on maintain");
  expect(errors, publish.includes("contents: write"), "codex-autonomy.yml: publish job needs scoped contents write");
  expect(errors, publish.includes("pull-requests: write"), "codex-autonomy.yml: publish job needs scoped pull-request write");
  expect(
    errors,
    publish.includes("vars.CODEX_AUTONOMY_ENABLED == 'true'"),
    "codex-autonomy.yml: publish job must retain the owner gate",
  );
  expect(errors, maintain.includes("github.ref == 'refs/heads/main'"), "codex-autonomy.yml: maintain job must run only from main");
  expect(errors, publish.includes("github.ref == 'refs/heads/main'"), "codex-autonomy.yml: publish job must run only from main");

  const checkoutCount = [...source.matchAll(/uses:\s*actions\/checkout@v7/g)].length;
  const nonPersistingCheckoutCount = [...source.matchAll(/persist-credentials:\s*false/g)].length;
  expect(errors, checkoutCount === 2, "codex-autonomy.yml: maintain and publish must each use one checkout");
  expect(
    errors,
    nonPersistingCheckoutCount === checkoutCount,
    "codex-autonomy.yml: every checkout must disable persisted credentials",
  );
  expect(
    errors,
    maintain.includes('git diff --cached --binary --full-index "$AUTONOMY_BASE"'),
    "codex-autonomy.yml: maintain job must package a binary-safe patch",
  );
  expect(errors, maintain.includes("actions/upload-artifact@v7"), "codex-autonomy.yml: maintain job must upload the patch artifact");
  expect(errors, publish.includes("actions/download-artifact@v8"), "codex-autonomy.yml: publish job must download the patch artifact");
  expect(errors, publish.includes("git apply --cached --binary"), "codex-autonomy.yml: publish job must stage the patch without changing the worktree");
  const secretScan = publish.indexOf("dir /patch/autonomy.patch --no-banner --redact --verbose");
  const push = publish.indexOf("git push");
  const publicationCheck = publish.indexOf('node scripts/ci/check-generated-patch.mjs autonomy "$GITHUB_SHA"');
  expect(errors, publicationCheck > publish.indexOf("git apply --cached --binary") &&
    publicationCheck < publish.indexOf("git commit"), "codex-autonomy.yml: staged publication policy must run before commit");
  expect(errors, secretScan >= 0, "codex-autonomy.yml: generated patch must be scanned for secrets");
  expect(errors, push >= 0 && secretScan < push, "codex-autonomy.yml: secret scan must complete before push");
  expect(errors, !maintain.includes("git push"), "codex-autonomy.yml: maintain job cannot push branches");
  expect(errors, !maintain.includes("gh pr create"), "codex-autonomy.yml: maintain job cannot open pull requests");

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateAiModelPublisherIsolation(source) {
  const errors = [];
  const build = jobBlock(source, "build");
  const publish = jobBlock(source, "publish");

  expect(errors, build.length > 0, "ai-model.yml: build job is missing");
  expect(errors, publish.length > 0, "ai-model.yml: isolated publish job is missing");
  expect(errors, build.includes("permissions:\n      contents: read"), "ai-model.yml: build job must be read-only");
  expect(errors, !build.includes("contents: write"), "ai-model.yml: build job cannot write repository contents");
  expect(errors, !build.includes("GH_TOKEN"), "ai-model.yml: build job cannot receive a GitHub write token");
  expect(errors, !build.includes("github.token"), "ai-model.yml: build job cannot receive github.token");
  expect(errors, build.includes("persist-credentials: false"), "ai-model.yml: build checkout cannot persist credentials");
  expect(errors, build.includes("actions/upload-artifact@v7"), "ai-model.yml: build job must upload the model artifact");
  expect(errors, !build.includes("gh release"), "ai-model.yml: build job cannot publish a release");

  expect(errors, publish.includes("needs: build"), "ai-model.yml: publish job must depend on build");
  expect(errors, publish.includes("github.ref == 'refs/heads/main'"), "ai-model.yml: releases must publish only from main");
  expect(errors, publish.includes("contents: write"), "ai-model.yml: publish job needs scoped contents write");
  expect(errors, publish.includes("actions/download-artifact@v8"), "ai-model.yml: publish job must download the model artifact");
  expect(errors, publish.includes("GH_TOKEN: ${{ github.token }}"), "ai-model.yml: publisher token must be step-scoped");
  expect(errors, !publish.includes("actions/checkout"), "ai-model.yml: publisher must not execute repository code");

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateTwinPhotosPublisherIsolation(source) {
  const errors = [];
  const fetch = jobBlock(source, "fetch");
  const publish = jobBlock(source, "publish");

  expect(errors, fetch.length > 0, "twin-photos.yml: fetch job is missing");
  expect(errors, publish.length > 0, "twin-photos.yml: isolated publish job is missing");
  expect(errors, fetch.includes("permissions:\n      contents: read"), "twin-photos.yml: fetch job must be read-only");
  expect(errors, !fetch.includes("contents: write"), "twin-photos.yml: fetch job cannot write repository contents");
  expect(errors, !fetch.includes("GH_TOKEN"), "twin-photos.yml: fetch job cannot receive a GitHub write token");
  expect(errors, !fetch.includes("github.token"), "twin-photos.yml: fetch job cannot receive github.token");
  expect(errors, fetch.includes("persist-credentials: false"), "twin-photos.yml: fetch checkout cannot persist credentials");
  expect(
    errors,
    fetch.includes('git diff --cached --binary --full-index "$GITHUB_SHA"'),
    "twin-photos.yml: fetch job must package a binary-safe patch",
  );
  expect(errors, fetch.includes("actions/upload-artifact@v7"), "twin-photos.yml: fetch job must upload the patch artifact");
  expect(errors, !fetch.includes("git push"), "twin-photos.yml: fetch job cannot push changes");

  expect(errors, publish.includes("needs: fetch"), "twin-photos.yml: publish job must depend on fetch");
  expect(
    errors,
    publish.includes("startsWith(github.ref, 'refs/heads/claude/')"),
    "twin-photos.yml: publisher must be limited to claude branches",
  );
  expect(errors, publish.includes("contents: write"), "twin-photos.yml: publish job needs scoped contents write");
  expect(errors, publish.includes("persist-credentials: false"), "twin-photos.yml: publish checkout cannot persist credentials");
  expect(errors, publish.includes("actions/download-artifact@v8"), "twin-photos.yml: publish job must download the patch artifact");
  expect(errors, publish.includes("git apply --cached --binary"), "twin-photos.yml: publisher must stage the patch without changing the worktree");
  const secretScan = publish.indexOf("dir /patch/twin-photos.patch --no-banner --redact --verbose");
  const push = publish.indexOf("git push");
  const publicationCheck = publish.indexOf('node scripts/ci/check-generated-patch.mjs photos "$GITHUB_SHA"');
  expect(errors, publicationCheck > publish.indexOf("git apply --cached --binary") &&
    publicationCheck < publish.indexOf("git commit"), "twin-photos.yml: staged publication policy must run before commit");
  expect(errors, secretScan >= 0, "twin-photos.yml: generated patch must be scanned for secrets");
  expect(errors, push >= 0 && secretScan < push, "twin-photos.yml: secret scan must complete before push");
  expect(errors, publish.includes("GH_TOKEN: ${{ github.token }}"), "twin-photos.yml: publisher token must be step-scoped");
  expect(errors, !/\b(?:pip|python3?)\b/.test(publish), "twin-photos.yml: publisher cannot execute generated Python code");

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateDataPublisherIsolation(name, source) {
  const producerName = DATA_PUBLISHERS.get(name);
  if (!producerName) throw new Error(`${name}: data publisher policy is not configured`);

  const errors = [];
  const producer = jobBlock(source, producerName);
  const publish = jobBlock(source, "publish");
  const needsProducer = new RegExp(`needs:\\s*(?:${producerName}|\\[[^\\]]*\\b${producerName}\\b[^\\]]*\\])`);

  expect(errors, producer.length > 0, `${name}: ${producerName} job is missing`);
  expect(errors, publish.length > 0, `${name}: isolated publish job is missing`);
  expect(errors, producer.includes("permissions:\n      contents: read"), `${name}: ${producerName} job must be read-only`);
  expect(errors, !producer.includes("contents: write"), `${name}: ${producerName} job cannot publish directly`);
  expect(errors, producer.includes("persist-credentials: false"), `${name}: producer checkout cannot persist credentials`);
  expect(errors, producer.includes("actions/upload-artifact@v7"), `${name}: producer must upload a release artifact`);
  expect(errors, !/gh release (?:create|upload|delete-asset)/.test(producer), `${name}: producer cannot mutate a release`);

  expect(errors, needsProducer.test(publish), `${name}: publisher must depend on ${producerName}`);
  expect(errors, publish.includes("github.ref == 'refs/heads/main'"), `${name}: publisher must be limited to main`);
  expect(errors, publish.includes("permissions:\n      contents: write"), `${name}: publisher needs scoped contents write`);
  expect(errors, publish.includes("actions/download-artifact@v8"), `${name}: publisher must download the release artifact`);
  expect(errors, publish.includes("GH_TOKEN: ${{ github.token }}"), `${name}: publisher token must be step-scoped`);
  expect(errors, !publish.includes("actions/checkout"), `${name}: publisher must not check out or execute repository code`);
  expect(errors, !publish.includes("secrets."), `${name}: publisher cannot receive production secrets`);

  if (name === "basemap.yml") {
    expect(errors, publish.includes("matrix.region"), "basemap.yml: publisher must preserve per-region isolation");
    expect(
      errors,
      publish.includes("name: basemap-${{ matrix.region }}"),
      "basemap.yml: publisher must download only its region artifact",
    );
  }

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateDataWorkflowSafety(name, source) {
  const errors = [];
  const artifactChecks = new Map([
    ["forests.yml", "name: forests-generator-check"],
    ["trails.yml", "name: trails-generator-check"],
    ["forest-type-pilot.yml", "name: ci-forest-type-validation"],
  ]);
  const artifactCheck = artifactChecks.get(name);
  if (artifactCheck) {
    expect(errors, source.includes(artifactCheck), `${name}: fast PR artifact smoke test is missing`);
  }

  if (name === "forest-type-pilot.yml") {
    expect(
      errors,
      source.includes("python -m py_compile scripts/forest_type/s2_leaf_type.py scripts/forest_type/zonal.py"),
      `${name}: fast Python validation is missing`,
    );
  }

  const heavyJobs = new Map([
    ["forests.yml", "build"],
    ["forest-type-pilot.yml", "map"],
    ["trails.yml", "build"],
  ]);
  const heavyJob = heavyJobs.get(name);
  if (heavyJob) {
    const block = jobBlock(source, heavyJob);
    expect(errors, block.length > 0, `${name}: ${heavyJob} job is missing`);
    expect(
      errors,
      block.includes("if: github.event_name != 'pull_request'"),
      `${name}: heavy data job must not run for pull requests`,
    );
    expect(errors, block.includes("contents: read"), `${name}: heavy data job must be read-only`);
    expect(errors, !block.includes("contents: write"), `${name}: heavy data job cannot publish directly`);
  }

  for (const jobName of MAIN_GATED_DATA_JOBS.get(name) ?? []) {
    const block = jobBlock(source, jobName);
    expect(errors, block.length > 0, `${name}: ${jobName} job is missing`);
    expect(
      errors,
      block.includes("github.ref == 'refs/heads/main'"),
      `${name}: ${jobName} job must be limited to main`,
    );
    if (block.includes("actions/checkout")) {
      expect(
        errors,
        block.includes("persist-credentials: false"),
        `${name}: ${jobName} checkout cannot persist credentials`,
      );
    }
  }

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateWaveAlertWorkflow(source) {
  const errors = [];
  expect(errors, source.includes("node scripts/ci/run-wave-alerts.mjs"), "wave-alerts.yml: guarded runner script is not used");
  expect(errors, source.includes("SUPABASE_PROJECT_ID: ${{ secrets.SUPABASE_PROJECT_ID }}"), "wave-alerts.yml: project ref is missing");
  const block = jobBlock(source, "alerts");
  expect(
    errors,
    block.includes("github.ref == 'refs/heads/main'"),
    "wave-alerts.yml: OIDC job must be limited to main before token minting is available",
  );
  expect(errors, block.includes("contents: read"), "wave-alerts.yml: alerts job must keep contents read-only");
  expect(errors, block.includes("id-token: write"), "wave-alerts.yml: alerts job must request an OIDC token");
  expect(errors, !block.includes("contents: write"), "wave-alerts.yml: alerts job cannot write repository contents");
  expect(
    errors,
    block.includes("persist-credentials: false"),
    "wave-alerts.yml: checkout cannot persist the repository credential",
  );
  expect(
    errors,
    !source.includes("SUPABASE_ACCESS_TOKEN"),
    "wave-alerts.yml: management token must not be exposed to the invocation job",
  );
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateShiftedClockDeno(source) {
  const errors = [];
  const unit = jobBlock(source, "unit");
  expect(errors, unit.length > 0, "test.yml: unit job is missing");
  const marker = "      - name: Shifted-clock Deno tests (non-blocking)";
  const start = unit.indexOf(marker);
  expect(errors, start >= 0, "test.yml: shifted-clock Deno step is missing from the unit job");
  const remainder = start >= 0 ? unit.slice(start + marker.length) : "";
  const nextStep = remainder.search(/\n {6}- (?:name:|uses:)/);
  const step = nextStep >= 0 ? remainder.slice(0, nextStep) : remainder;

  expect(errors, step.includes("continue-on-error: true"), "test.yml: shifted-clock Deno step must be non-blocking");
  expect(errors, step.includes("sudo apt-get install --yes faketime"), "test.yml: faketime installation is missing");
  expect(
    errors,
    step.includes("for offset in +18d +42d +193d; do"),
    "test.yml: shifted-clock Deno step must cover +18d, +42d and +193d",
  );
  expect(
    errors,
    step.includes('if faketime -f "$offset" deno test $DENO_FLAGS --no-check'),
    "test.yml: shifted-clock suite must run every Deno offset without stopping early",
  );
  expect(errors, step.includes("status=1"), "test.yml: shifted-clock failures must be accumulated");
  expect(errors, step.includes('exit "$status"'), "test.yml: shifted-clock failures must be reported after every offset");
  expect(errors, !step.includes("flutter test"), "test.yml: Flutter must not run under faketime");
  if (errors.length) throw new Error(errors.join("\n"));
}

/**
 * Розібраний процес у звичайному вигляді. Правила нижче читають і структуру, і рядки файлу, тож форми, які YAML
 * розуміє, а рядкові правила — ні, не вживаємо: ключ — просте слово в одному рядку, без повторів, тегів, якорів,
 * посилань і відображень у фігурних дужках.
 */
export function parsePlainYaml(name, source) {
  const doc = parseDocument(source, { uniqueKeys: true });
  const errors = [...doc.errors, ...doc.warnings].map((error) => `${name}: ${error.message.split("\n")[0]}`);
  if (errors.length) throw new Error(errors.join("\n"));
  const reject = (what) => errors.push(`${name}: ${what} is not allowed in workflows`);
  visit(doc, {
    Pair(_, { key }) {
      if (!isScalar(key) || key.type !== "PLAIN" || !/^[\w.$-]+$/.test(key.source ?? "") || key.source === "<<") reject("a key that is not one plain word");
    },
    Map(_, node) {
      if (node.flow && node.items.length) reject("a mapping in braces");
    },
  });
  // Знаки самого YAML; текст значень лексер віддає окремо, з власною позначкою попереду.
  for (const token of new Lexer().lex(source)) {
    if (/^[!&*]/.test(token) || token === "?") reject("a YAML tag, anchor, alias or explicit key");
  }
  if (!isMap(doc.contents)) reject("a document that is not a mapping");
  if (errors.length) throw new Error([...new Set(errors)].join("\n"));
  return doc;
}

/** Усі значення під ключем [key], де б він не стояв. */
function valuesOf(doc, key) {
  const found = [];
  visit(doc, { Pair: (_, pair) => void (pair.key.value === key && found.push(pair.value)) });
  return found;
}

/** Кожна дія GitHub — лише перевірений коміт; оновлення версії змінює SHA тут і в процесах разом. */
const REVIEWED_ACTIONS = new Map([
  ["actions/checkout", ["3d3c42e5aac5ba805825da76410c181273ba90b1", "v7"]],
  ["actions/cache", ["55cc8345863c7cc4c66a329aec7e433d2d1c52a9", "v6"]],
  ["actions/cache/restore", ["55cc8345863c7cc4c66a329aec7e433d2d1c52a9", "v6"]],
  ["actions/setup-java", ["d1374f8ac74474200d16ef8ecee22c7ae7a51880", "v6"]],
  ["actions/setup-node", ["249970729cb0ef3589644e2896645e5dc5ba9c38", "v6"]],
  ["actions/setup-python", ["6d4fd22b20465ccc0f7354476588e8df7c9ca0e0", "v7"]],
  ["actions/upload-artifact", ["cf430e030ddbb5b0abf93d22962f4752f3646cd9", "v7"]],
  ["actions/download-artifact", ["9000827ccba6bdab643e8b6fd33ac0654aef8333", "v8"]],
  ["denoland/setup-deno", ["22d081ff2d3a40755e97629de92e3bcbfa7cf2ed", "v2"]],
  ["softprops/action-gh-release", ["b8fc24e13ab96efed5a0dd7ec0e96411a26065e3", "v3"]],
  ["subosito/flutter-action", ["65e5822761c45b7f5db6a348c78e39e77e3ff2dc", "v2"]],
  ["supabase/setup-cli", ["689adcfb80d947100a1eab127289b97d1fb07b13", "v3"]],
]);

export function validateActionPins(name, source) {
  const errors = [];
  // Кожна згадка ключа `uses`, а не лише звичний рядок: `- { uses: … }`, `? uses`, `!!str uses`, якір чи екранування
  // YAML теж прочитає, а перевірка нижче — ні. Такі форми не вживаємо, тож просто відхиляємо.
  for (const line of source.split(/\r?\n/)) {
    if (/^\s*#/.test(line)) continue;
    const plain = /^[ \t]*(?:-[ \t]+)?["']?uses["']?[ \t]*:/.test(line);
    const hidden = /(?:^|[\s{,"'?&!-])uses["']?\s*:/.test(line) || /^\s*(?:-\s+)?\?\s/.test(line) || /"[^"]*\\[xuU][^"]*"\s*:/.test(line);
    expect(errors, plain || !hidden, `${name}: write uses as a plain "uses:" line: ${line.trim()}`);
  }
  for (const [line] of source.matchAll(/^[ \t]*(?:-[ \t]+)?["']?uses["']?[ \t]*:.*$/gm)) {
    const value = line.replace(/^.*?uses["']?[ \t]*:[ \t]*/, "").trim();
    if (/^["']?\.\//.test(value)) continue; // дія чи процес цього репозиторію
    const match = /^([^\s"'@#]+)@([0-9a-f]{40}) # (v\d+)$/.exec(value);
    const reviewed = REVIEWED_ACTIONS.get(match?.[1] ?? value.replace(/^["']/, "").split("@")[0]);
    expect(errors, reviewed !== undefined, `${name}: unreviewed action ${value}`);
    if (reviewed !== undefined) {
      expect(errors, match?.[2] === reviewed[0] && match?.[3] === reviewed[1], `${name}: ${value} must use its reviewed immutable pin`);
    }
  }
  if (errors.length) throw new Error(errors.join("\n"));
  // Те саме значення, але прочитане як YAML: що побачив GitHub, те й перевіряємо.
  const doc = parsePlainYaml(name, source);
  for (const node of valuesOf(doc, "uses")) {
    const value = isScalar(node) ? String(node.value) : "";
    if (/^\.\/[\w./-]+$/.test(value) && !value.includes("..")) continue;
    const [action, sha] = value.split("@");
    const reviewed = REVIEWED_ACTIONS.get(action);
    expect(errors, reviewed !== undefined, `${name}: unreviewed action ${value}`);
    if (reviewed) expect(errors, node.type === "PLAIN" && value === `${action}@${reviewed[0]}` && sha === reviewed[0], `${name}: ${value} must use its reviewed immutable pin`);
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

/** `дія@SHA # v7` → `дія@v7`: решта правил нижче читають основну версію (SHA вже перевірено). */
export function pinsAsMajors(source) {
  return source.replace(/(uses:[ \t]*[^\s"'@#]+)@[0-9a-f]{40} # (v\d+)(?=[ \t]*$)/gm, "$1@$2");
}

/** `pip install` лише з точними версіями або зі списку `-r`; `--index-url` — адреса сховища, не пакет. */
export function validatePythonPins(name, source) {
  const errors = [];
  const text = source.replace(/\\\r?\n/g, " ");
  for (const [, args] of text.matchAll(/pip3? install([^\n&|;']*)/g)) {
    const words = args.trim().split(/\s+/).map((word) => word.replace(/^["']|["']$/g, ""));
    for (let index = 0; index < words.length; index += 1) {
      if (["--index-url", "-r"].includes(words[index])) index += 1;
      else if (!words[index].startsWith("-")) {
        expect(errors, /^[\w.-]+==[\w.]+$/.test(words[index]), `${name}: Python package ${words[index]} must have an exact version`);
      }
    }
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

/** Параметри docker, після яких окремим словом іде значення. Невідомий параметр — відмова, а не здогад. */
const DOCKER_VALUE_FLAGS = new Set(["-v", "--volume", "-w", "--workdir", "-e", "--env", "--env-file", "-u", "--user", "--name", "--network", "--entrypoint", "-p", "--publish", "--platform", "--mount"]);
const DOCKER_SWITCHES = new Set(["--rm", "-i", "-t", "-it", "-d", "--detach", "--read-only", "--init", "-q", "--quiet"]);

const dockerImage = (args) =>
  imageOf((args.match(/(?:[^\s"']|"[^"]*"|'[^']*')+/g) ?? []).map((word) => word.replace(/^(["'])(.*)\1$/, "$2")));

/** Образ у команді docker — перше слово, що не є параметром; `null` — не розібрали. */
function imageOf(words) {
  for (let index = 0; index < words.length; index += 1) {
    const word = words[index];
    if (!word.startsWith("-")) return word;
    if (DOCKER_VALUE_FLAGS.has(word)) index += 1;
    else if (!DOCKER_SWITCHES.has(word) && !(word.startsWith("--") && word.includes("="))) return null;
  }
  return null;
}

/** Команди docker, які не завантажують образів. Решта — відмова: `build`, `compose` тощо тягнуть образи самі. */
const DOCKER_LOCAL = new Set(["version", "info", "ps", "logs", "stop", "rm", "inspect"]);
const PULLS = new Set(["run", "pull", "create"]);

/**
 * Команди скрипту оболонки: кожна — перелік слів без лапок; `$` у слові означає частину, відому лише під час роботи.
 * Читаємо звичний запис процесів (лапки, `$(…)`, `bash -c`, присвоєння, `case`), а не всю мову оболонки.
 */
function shellCommands(script) {
  const commands = [];
  let words = [], word = null, at = 0;
  const add = (text) => { word = (word ?? "") + text; };
  const endWord = () => { if (word !== null) words.push(word); word = null; };
  const endCommand = () => { endWord(); if (words.length) commands.push(words); words = []; };
  /** Вміст дужок від [from]; вкладені дужки й лапки враховано. */
  const inside = (from, open, close) => {
    let depth = 1, quote = "", index = from;
    for (; index < script.length && depth > 0; index += 1) {
      const c = script[index];
      if (c === "\\" && quote !== "'") index += 1;
      else if (quote) { if (c === quote) quote = ""; }
      else if (c === "'" || c === '"') quote = c;
      else if (c === open) depth += 1;
      else if (c === close) depth -= 1;
    }
    return [script.slice(from, index - 1), index];
  };
  /** `$…` і зворотні лапки: підставлене значення — `$`, а вкладені команди читаємо окремо. */
  const substitution = () => {
    add("$");
    if (script[at] === "`") {
      const end = script.indexOf("`", at + 1);
      commands.push(...shellCommands(script.slice(at + 1, end < 0 ? undefined : end)));
      at = end < 0 ? script.length : end + 1;
    } else if (script[at + 1] === "(") {
      const [body, next] = inside(at + 2, "(", ")");
      if (!body.startsWith("(")) commands.push(...shellCommands(body));
      at = next;
    } else if (script[at + 1] === "{") at = inside(at + 2, "{", "}")[1];
    else at += 1 + (/^(?:\w+|[@*#?$!-])/.exec(script.slice(at + 1))?.[0].length ?? 0);
  };
  while (at < script.length) {
    const c = script[at];
    if (c === "\\") {
      if (script[at + 1] !== "\n") add(script[at + 1] ?? ""); // перенесений рядок продовжує команду
      at += 2;
    } else if (c === "'") {
      const end = script.indexOf("'", at + 1);
      add(script.slice(at + 1, end < 0 ? undefined : end));
      at = end < 0 ? script.length : end + 1;
    } else if (c === '"') {
      add("");
      for (at += 1; at < script.length && script[at] !== '"';) {
        if (script[at] === "$" || script[at] === "`") substitution();
        else {
          if (script[at] === "\\") at += 1;
          if (script[at] !== "\n" || script[at - 1] !== "\\") add(script[at] ?? "");
          at += 1;
        }
      }
      at += 1;
    } else if (c === "$" || c === "`") substitution();
    else if (c === "#" && word === null) at = script.indexOf("\n", at) < 0 ? script.length : script.indexOf("\n", at);
    else if (c === "(" && word?.endsWith("=")) at = inside(at + 1, "(", ")")[1]; // перелік у змінній
    else if ((c === "<" || c === ">") && script[at + 1] === "(") { add("$"); at += 1; }
    else if (/[&|()]/.test(c) && words.includes("[[") && !words.includes("]]")) { endWord(); at += 1; } // умова, а не команди
    else if (c === ")") {
      endWord();
      // `зразок)` у case — не команда; дужки підоболонки закриваються після повної команди.
      if (words.length === 1 && /[*?[]/.test(words[0])) words = [];
      endCommand();
      at += 1;
    } else if (/[\n;&|(]/.test(c)) { endCommand(); at += 1; }
    else if (/\s/.test(c)) { endWord(); at += 1; }
    else { add(c); at += 1; }
  }
  endCommand();
  return commands;
}

const SHELL_PREFIXES = new Set(["then", "do", "else", "elif", "if", "while", "until", "!", "{", "exec", "command", "builtin", "sudo", "env", "nohup", "time", "xargs"]);
const SHELLS = new Set(["bash", "sh", "zsh", "dash", "ksh"]);
/** Перевірений виняток: вивід власного інструмента локальної бази для тестів. */
const REVIEWED_EVAL = 'eval "$(supabase status -o env)"';

/** Команда після `-c`: перше слово, що не є параметром оболонки чи його значенням. */
function inlineScript(words) {
  for (let index = 0; index < words.length; index += 1) {
    if (/^[-+][a-zA-Z]*[oO]$/.test(words[index])) index += 1;
    else if (!/^[-+]/.test(words[index])) return words[index];
  }
  return "$";
}

/**
 * Скрипт кроку: кожна команда docker — з закріпленим образом або така, що образів не тягне, а назви команд написано
 * прямо. Це правило проти недогляду, а не пісочниця: незрозуміле відхиляємо, щоб його переглянула людина.
 */
function scriptProblems(script) {
  const docker = [], unclear = [];
  const base = (word) => word.slice(word.lastIndexOf("/") + 1);
  const nested = (script) => {
    const found = scriptProblems(script);
    docker.push(...found.docker);
    unclear.push(...found.unclear);
  };
  for (const all of shellCommands(script.replaceAll(REVIEWED_EVAL, "true"))) {
    // У `env` дозволено лише присвоєння: його параметри можуть розбирати рядок на нову команду.
    if (all.some((word, index) => base(word) === "env" && all[index + 1]?.startsWith("-"))) unclear.push(all.join(" "));
    let words = all;
    while (words.length && (SHELL_PREFIXES.has(base(words[0])) || /^\w+\+?=/.test(words[0]) || (words !== all && words[0].startsWith("-")))) words = words.slice(1);
    if (!words.length) continue;
    const name = base(words[0]), line = words.join(" ");
    if (/[$*?]/.test(name) || /^[[{]./.test(name) && name !== "[[") unclear.push(line);
    if (["eval", "alias"].includes(name) || (["source", "."].includes(name) && base(words[1] ?? "$").includes("$"))) unclear.push(line);
    // Оболонка може стояти й після іншої команди (`timeout 60 bash -c …`), а `c` — серед інших її параметрів.
    const shell = all.findIndex((word) => SHELLS.has(base(word)));
    const inline = shell < 0 ? -1 : all.findIndex((word, index) => index > shell && /^-[a-zA-Z]*c[a-zA-Z]*$/.test(word));
    if (inline > 0) nested(inlineScript(all.slice(inline + 1)));
    else if (SHELLS.has(name) && base(words.slice(1).find((word) => !word.startsWith("-")) ?? "$").includes("$")) unclear.push(line);
    words.forEach((word, index) => {
      // Ціла команда одним словом — її виконає хтось інший, тож читаємо її так само.
      if (word !== script && /\s/.test(word) && /(?:^|[\s/])(?:docker|podman|nerdctl|docker-compose)\s/.test(word)) nested(word);
      if (["podman", "nerdctl", "docker-compose"].includes(base(word))) docker.push("another container tool");
      if (/[$*?]/.test(base(word)) && PULLS.has(words[index + 1])) unclear.push(line);
      if (base(word) !== "docker") return;
      const args = words.slice(index + 1);
      if (["container", "image"].includes(args[0])) args.shift();
      if (DOCKER_LOCAL.has(args[0])) return;
      // Параметр перед командою або невідома команда — не вгадуємо.
      if (!PULLS.has(args[0]) || !PINNED_IMAGE.test(imageOf(args.slice(1)) ?? "")) docker.push(line);
    });
  }
  return { docker, unclear };
}

const PINNED_IMAGE = /^[\w./-]+:[\w.-]+@sha256:[0-9a-f]{64}$/;

/** Контейнери процесу, прочитані як YAML: `container`, `services.*.image` і скрипти `run`. */
export function validateContainerStructure(name, source) {
  const errors = [];
  const doc = parsePlainYaml(name, source);
  const image = (node) => {
    const value = isScalar(node) ? String(node.value) : isMap(node) ? String(node.get("image") ?? "") : "";
    expect(errors, PINNED_IMAGE.test(value), `${name}: container image ${value} must be pinned by sha256 digest`);
  };
  valuesOf(doc, "container").forEach(image);
  valuesOf(doc, "image").forEach(image);
  // Своя оболонка — це теж команда, якої правила про скрипти не читають.
  for (const node of valuesOf(doc, "shell")) {
    expect(errors, isScalar(node) && ["bash", "sh", "python", "pwsh"].includes(node.value), `${name}: shell must be a standard one`);
  }
  for (const node of valuesOf(doc, "run")) {
    if (!isScalar(node)) {
      if (isMap(node) || isSeq(node)) continue; // defaults.run — параметри оболонки, а не команда
      errors.push(`${name}: run must be a plain script`);
      continue;
    }
    const { docker, unclear } = scriptProblems(String(node.value));
    for (const problem of docker) errors.push(`${name}: docker image must be pinned by sha256 digest: ${problem}`);
    for (const problem of unclear) errors.push(`${name}: write the command plainly so that it can be reviewed: ${problem}`);
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

/** Образи `docker run` / `docker pull` і `image:` — лише з хешем вмісту: тег можуть переписати. */
export function validateContainerPins(name, source) {
  const errors = [];
  const text = source.replace(/\\\r?\n/g, " ");
  for (const [, args] of text.matchAll(/\bdocker\s+(?:container\s+|image\s+)?(?:run|pull|create)\b([^\n|;&]*)/g)) {
    // Саме образ, а не будь-яке слово команди: хеш в аргументах самої програми нічого не закріплює.
    expect(errors, PINNED_IMAGE.test(dockerImage(args) ?? ""), `${name}: docker image must be pinned by sha256 digest:${args}`);
  }
  for (const [, image] of text.matchAll(/^\s*(?:-\s+)?(?:image|container):[ \t]*["']?([^\s"'#]+)/gm)) {
    expect(errors, PINNED_IMAGE.test(image), `${name}: container image ${image} must be pinned by sha256 digest`);
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

const REMOTE_IMPORT = /(?:from|import)\s*\(?\s*["']((?:npm:|jsr:|https?:)[^"']+)["']/g;

/** Серверний код: лише `npm:` / `jsr:` з точною версією — саме її отримає production. */
export function validateRemoteImports(name, source) {
  const errors = [];
  for (const [, specifier] of source.matchAll(REMOTE_IMPORT)) {
    expect(
      errors,
      /^(?:npm|jsr):(?:@[\w.-]+\/)?[\w.-]+@\d+\.\d+\.\d+(?:-[\w.]+)?(?:\/[\w./-]+)?$/.test(specifier),
      `${name}: ${specifier} must be an exact npm: or jsr: version`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

// Store signing separately requires immutable pins.
function matchesActionMajor(name, match, requiredMajor) {
  if (match[1] === requiredMajor) return true;
  if (name !== "android-store.yml" || !/^[0-9a-f]{40}$/.test(match[1])) return false;
  const suffix = match.input.slice(match.index + match[0].length).split(/\r?\n/, 1)[0];
  return suffix.trim() === `# ${requiredMajor}`;
}

export function validateSecurityScanCheckout(source) {
  const block = jobBlock(source, "gitleaks");
  const step = block.match(/^ {6}- uses: actions\/checkout@[^\n]+(?:\r?\n {8}[^\n]+)*/m)?.[0] ?? "";
  if (!/^ {10}persist-credentials: false\s*$/m.test(step)) {
    throw new Error("security.yml: the Gitleaks checkout must not persist the repository credential");
  }
}

export function validateArtifactActionMajors(name, source) {
  const errors = [];
  const requiredMajors = new Map([
    ["actions/upload-artifact", "v7"],
    ["actions/download-artifact", "v8"],
  ]);

  for (const [action, requiredMajor] of requiredMajors) {
    const pattern = new RegExp(`uses:\\s*${action.replace("/", "\\/")}@([^\\s#]+)`, "g");
    for (const match of source.matchAll(pattern)) {
      expect(
        errors,
        matchesActionMajor(name, match, requiredMajor),
        `${name}: ${action} must use ${requiredMajor}, found ${match[1]}`,
      );
    }
  }

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateReleaseActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*softprops\/action-gh-release@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      matchesActionMajor(name, match, "v3"),
      `${name}: softprops/action-gh-release must use v3, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateSetupDenoActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*denoland\/setup-deno@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      match[1] === "v2",
      `${name}: denoland/setup-deno must use v2, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateCheckoutActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*actions\/checkout@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      matchesActionMajor(name, match, "v7"),
      `${name}: actions/checkout must use v7, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateCacheActionMajors(name, source) {
  const errors = [];
  const requiredMajors = new Map([
    ["actions/cache", "v6"],
    ["actions/cache/restore", "v6"],
  ]);

  for (const [action, requiredMajor] of requiredMajors) {
    const pattern = new RegExp(`uses:\\s*${action.replaceAll("/", "\\/")}@([^\\s#]+)`, "g");
    for (const match of source.matchAll(pattern)) {
      expect(
        errors,
        match[1] === requiredMajor,
        `${name}: ${action} must use ${requiredMajor}, found ${match[1]}`,
      );
    }
  }

  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateSetupPythonActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*actions\/setup-python@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      match[1] === "v7",
      `${name}: actions/setup-python must use v7, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateSetupNodeActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*actions\/setup-node@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      match[1] === "v6",
      `${name}: actions/setup-node must use v6, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateSetupJavaActionMajor(name, source) {
  const errors = [];
  const pattern = /uses:\s*actions\/setup-java@([^\s#]+)/g;
  for (const match of source.matchAll(pattern)) {
    expect(
      errors,
      matchesActionMajor(name, match, "v6"),
      `${name}: actions/setup-java must use v6, found ${match[1]}`,
    );
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateSupabaseSetupCliAction(name, source) {
  const errors = [];
  const lines = source.split(/\r?\n/);

  for (let start = 0; start < lines.length; start += 1) {
    const stepStart = /^(\s*)-\s+[\w-]+:/.exec(lines[start]);
    if (!stepStart) continue;

    const stepIndent = stepStart[1].length;
    let end = start + 1;
    while (end < lines.length) {
      const nextItem = /^(\s*)-\s+[\w-]+:/.exec(lines[end]);
      if (nextItem && nextItem[1].length === stepIndent) break;
      end += 1;
    }

    const step = lines.slice(start, end);
    const usesPattern = new RegExp(
      `^(?:\\s{${stepIndent}}-\\s+|\\s{${stepIndent + 2}})uses:\\s*supabase/setup-cli@([^\\s#]+)`,
    );
    const uses = step.map((line) => usesPattern.exec(line)).find(Boolean);
    if (!uses) continue;

    expect(
      errors,
      uses[1] === "v3",
      `${name}: supabase/setup-cli must use v3, found ${uses[1]}`,
    );

    const withIndent = stepIndent + 2;
    const withIndex = step.findIndex((line) => new RegExp(`^\\s{${withIndent}}with:\\s*(?:#.*)?$`).test(line));
    // Деплой — перевірена 2.1.4; тести — версія, що вміє Postgres 17, як у production.
    const reviewedVersion = ["test.yml", "integration.yml"].includes(name) ? "2.122.1" : "2.1.4";
    const versionPattern = new RegExp(
      `^\\s{${withIndent + 2}}version:\\s*(["']?)${reviewedVersion.replaceAll(".", "\\.")}\\1\\s*(?:#.*)?$`,
    );
    let hasReviewedVersion = false;
    if (withIndex >= 0) {
      for (let index = withIndex + 1; index < step.length; index += 1) {
        const line = step[index];
        if (!line.trim() || /^\s*#/.test(line)) continue;
        const indentation = /^\s*/.exec(line)[0].length;
        if (indentation <= withIndent) break;
        if (versionPattern.test(line)) hasReviewedVersion = true;
      }
    }
    expect(
      errors,
      hasReviewedVersion,
      `${name}: supabase/setup-cli must keep the reviewed CLI ${reviewedVersion} pin`,
    );

    start = end - 1;
  }
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateBasemapToolchain(source) {
  const errors = [];
  expect(errors, source.includes("uses: actions/setup-java@v6"), "basemap.yml: setup-java must use v6");
  expect(errors, /java-version:\s*['\"]25['\"]/.test(source), "basemap.yml: Planetiler requires Java 25");
  expect(
    errors,
    /^  PT_JAR_VERSION:\s*v\d+\.\d+\.\d+\s*$/m.test(source),
    "basemap.yml: Planetiler version must be pinned to a release tag",
  );
  expect(
    errors,
    /^  PT_JAR_SHA256:\s*[a-f0-9]{64}\s*$/m.test(source),
    "basemap.yml: Planetiler SHA-256 must be pinned",
  );
  expect(
    errors,
    source.includes("releases/download/${PT_JAR_VERSION}/planetiler.jar"),
    "basemap.yml: Planetiler download must use the pinned release tag",
  );
  expect(errors, !source.includes("/releases/latest/"), "basemap.yml: floating Planetiler latest release is forbidden");
  expect(
    errors,
    source.includes('echo "$PT_JAR_SHA256  planetiler.jar" | sha256sum --check --strict'),
    "basemap.yml: Planetiler checksum verification is missing",
  );
  expect(
    errors,
    source.includes("java -jar planetiler.jar --version"),
    "basemap.yml: Planetiler compatibility check is missing",
  );
  expect(
    errors,
    source.includes("key: planetiler-sources-${{ env.PT_JAR_VERSION }}-${{ steps.week.outputs.week }}"),
    "basemap.yml: Planetiler source cache must include the pinned version",
  );
  // Planetiler reads every PLANETILER_* environment variable as its own option (PLANETILER_VERSION →
  // --version), so such names break the build: 2026-12-08 every region failed with
  // `--version: expected true or false, got "v0.11.1"`.
  expect(
    errors,
    !/^\s*PLANETILER_[A-Z0-9_]*\s*:/m.test(source),
    "basemap.yml: PLANETILER_* env names are read by Planetiler as options; use another prefix",
  );
  if (errors.length) throw new Error(errors.join("\n"));
}

export function validateCheckoutCredentialIsolation(name, source) {
  const lines = source.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    if (!/^\s*(?:-\s*)?uses:\s*actions\/checkout@/.test(lines[i])) continue;
    const indent = lines[i].search(/\S/) - (/^\s*-/.test(lines[i]) ? 0 : 2);
    const block = [];
    for (let j = i + 1; j < lines.length; j++) {
      if (lines[j].trim() && lines[j].search(/\S/) <= indent) break;
      block.push(lines[j]);
    }
    const withIndex = block.findIndex((line) => line.search(/\S/) === indent + 2 && line.trim() === "with:");
    const inputs = [];
    if (withIndex >= 0) {
      for (const line of block.slice(withIndex + 1)) {
        if (line.trim() && line.search(/\S/) <= indent + 2) break;
        inputs.push(line);
      }
    }
    if (!inputs.some((line) => line.search(/\S/) === indent + 4 && /^\s+persist-credentials:\s*false\s*$/.test(line))) {
      throw new Error(name + ": checkout must disable persisted credentials");
    }
  }
}

export function checkRepository(root) {
  const workflowsRoot = resolve(root, ".github/workflows");
  const files = readdirSync(workflowsRoot)
    .filter((file) => /\.ya?ml$/.test(file))
    .sort();
  const writeScoped = [];
  for (const file of files) {
    const raw = readFileSync(resolve(workflowsRoot, file), "utf8");
    validateActionPins(file, raw);
    validatePythonPins(file, raw);
    validateContainerPins(file, raw);
    validateContainerStructure(file, raw);
    const source = pinsAsMajors(raw);
    const result = validateWorkflowPermissions(basename(file), source);
    if (result.writes.length) writeScoped.push(file);
    if (file === "smoke-test.yml") validateSmokeSecretMasking(source);
    if (file === "security.yml") validateSecurityScanCheckout(source);
    if (file === "wave-alerts.yml") validateWaveAlertWorkflow(source);
    if (file === "codex-autonomy.yml") validateAutonomyCredentialIsolation(source);
    if (file === "ai-model.yml") validateAiModelPublisherIsolation(source);
    if (file === "android-native-bundle.yml") validateNativeBundleIsolation(source);
    if (file === "twin-photos.yml") validateTwinPhotosPublisherIsolation(source);
    if (DATA_PUBLISHERS.has(file)) validateDataPublisherIsolation(file, source);
    if (PRIVILEGED_MAIN_JOBS.has(file)) validatePrivilegedWorkflowRefIsolation(file, source);
    if (file === "test.yml") validateShiftedClockDeno(source);
    if (file === "basemap.yml") validateBasemapToolchain(source);
    validateCacheActionMajors(file, source);
    validateCheckoutActionMajor(file, source);
    validateCheckoutCredentialIsolation(file, source);
    validateReleaseActionMajor(file, source);
    validateSetupDenoActionMajor(file, source);
    validateSupabaseSetupCliAction(file, source);
    validateSetupJavaActionMajor(file, source);
    validateSetupNodeActionMajor(file, source);
    validateSetupPythonActionMajor(file, source);
    validateArtifactActionMajors(file, source);
    if (
      file === "codex-autonomy.yml" ||
      file === "deploy.yml" ||
      file === "smoke-test.yml" ||
      file === "wave-alerts.yml" ||
      PRIVILEGED_MAIN_JOBS.has(file) ||
      DATA_WORKFLOWS.has(file)
    ) {
      validateProductionSecretScope(file, source);
    }
    if (DATA_WORKFLOWS.has(file)) validateDataWorkflowSafety(file, source);
  }
  const actionsRoot = resolve(root, ".github/actions");
  for (const file of readdirSync(actionsRoot, { recursive: true }).map(String).filter((path) => /\.ya?ml$/.test(path))) {
    const raw = readFileSync(resolve(actionsRoot, file), "utf8");
    validateActionPins(`actions/${file}`, raw);
    validatePythonPins(`actions/${file}`, raw);
    validateContainerStructure(`actions/${file}`, raw);
  }
  for (const directory of ["supabase", "scripts"]) {
    for (const file of readdirSync(resolve(root, directory), { recursive: true }).map(String).filter((path) => path.endsWith(".ts"))) {
      validateRemoteImports(`${directory}/${file}`, readFileSync(resolve(root, directory, file), "utf8"));
    }
  }
  return { workflows: files.length, writeScoped };
}

const currentFile = fileURLToPath(import.meta.url);
if (process.argv[1] && resolve(process.argv[1]) === currentFile) {
  const result = checkRepository(resolve(dirname(currentFile), "../.."));
  console.log(`Workflow permissions valid: ${result.workflows} explicit, ${result.writeScoped.length} reviewed write-scoped`);
}
