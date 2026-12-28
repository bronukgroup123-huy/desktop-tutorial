import { assert, assertEquals } from "jsr:@std/assert@1.0.19";
import {
  isTrustedWaveAlertClaims,
  verifyGitHubActionsOidc,
} from "../../functions/_shared/github-actions-oidc.ts";

const SHA = "0123456789abcdef0123456789abcdef01234567";
const trustedClaims = {
  repository: "bronukgroup123-huy/desktop-tutorial",
  repository_id: "1362714474",
  ref: "refs/heads/main",
  ref_type: "branch",
  workflow_ref:
    "bronukgroup123-huy/desktop-tutorial/.github/workflows/wave-alerts.yml@refs/heads/main",
  workflow_sha: SHA,
  sha: SHA,
  event_name: "schedule",
  runner_environment: "github-hosted",
};

Deno.test("GitHub OIDC: exact scheduled workflow claims are trusted", () => {
  assert(isTrustedWaveAlertClaims(trustedClaims));
  assert(isTrustedWaveAlertClaims({ ...trustedClaims, event_name: "workflow_dispatch" }));
});

Deno.test("GitHub OIDC: repository, ref, workflow, event and runner checks fail closed", () => {
  const mutations = [
    { repository_id: "999" },
    { repository: "attacker/fork" },
    { ref: "refs/heads/feature" },
    { ref_type: "tag" },
    { workflow_ref: "bronukgroup123-huy/desktop-tutorial/.github/workflows/other.yml@refs/heads/main" },
    { event_name: "pull_request" },
    { runner_environment: "self-hosted" },
    { workflow_sha: "fedcba9876543210fedcba9876543210fedcba98" },
    { sha: "not-a-sha" },
  ];
  for (const mutation of mutations) {
    assertEquals(isTrustedWaveAlertClaims({ ...trustedClaims, ...mutation }), false);
  }
});

Deno.test("GitHub OIDC: verifier pins issuer, audience, RS256 and token age", async () => {
  let receivedOptions: Record<string, unknown> | null = null;
  const verified = await verifyGitHubActionsOidc(
    "header.payload.signature",
    "https://project.supabase.co/functions/v1/v1-wave-alerts",
    (_token, _key, options) => {
      receivedOptions = options;
      return Promise.resolve({ payload: trustedClaims });
    },
  );
  assert(verified);
  assertEquals(receivedOptions, {
    algorithms: ["RS256"],
    audience: "https://project.supabase.co/functions/v1/v1-wave-alerts",
    issuer: "https://token.actions.githubusercontent.com",
    maxTokenAge: "10m",
  });
});

Deno.test("GitHub OIDC: signature/JWKS verification failures are unauthorized", async () => {
  const verified = await verifyGitHubActionsOidc(
    "header.payload.signature",
    "https://project.supabase.co/functions/v1/v1-wave-alerts",
    () => Promise.reject(new Error("bad signature")),
  );
  assertEquals(verified, false);
});
