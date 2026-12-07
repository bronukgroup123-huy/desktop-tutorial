import { createRemoteJWKSet, jwtVerify } from "npm:jose@6.3.0";

const GITHUB_OIDC_ISSUER = "https://token.actions.githubusercontent.com";
const GITHUB_OIDC_JWKS = createRemoteJWKSet(
  new URL("https://token.actions.githubusercontent.com/.well-known/jwks"),
);
const REPOSITORY = "bronukgroup123-huy/desktop-tutorial";
const REPOSITORY_ID = "1362714474";
const MAIN_REF = "refs/heads/main";
const WORKFLOW_REF = `${REPOSITORY}/.github/workflows/wave-alerts.yml@${MAIN_REF}`;
const ALLOWED_EVENTS = new Set(["schedule", "workflow_dispatch"]);

type Claims = Record<string, unknown>;
type JwtVerifier = (
  token: string,
  key: unknown,
  options: Record<string, unknown>,
) => Promise<{ payload: Claims }>;

export function isTrustedWaveAlertClaims(payload: Claims): boolean {
  const sha = payload.sha;
  return payload.repository === REPOSITORY &&
    payload.repository_id === REPOSITORY_ID &&
    payload.ref === MAIN_REF &&
    payload.ref_type === "branch" &&
    payload.workflow_ref === WORKFLOW_REF &&
    payload.runner_environment === "github-hosted" &&
    typeof payload.event_name === "string" &&
    ALLOWED_EVENTS.has(payload.event_name) &&
    typeof sha === "string" &&
    /^[a-f0-9]{40}$/.test(sha) &&
    payload.workflow_sha === sha;
}

export async function verifyGitHubActionsOidc(
  token: string,
  audience: string,
  verify: JwtVerifier = jwtVerify as unknown as JwtVerifier,
): Promise<boolean> {
  try {
    const { payload } = await verify(token, GITHUB_OIDC_JWKS, {
      algorithms: ["RS256"],
      audience,
      issuer: GITHUB_OIDC_ISSUER,
      maxTokenAge: "10m",
    });
    return isTrustedWaveAlertClaims(payload);
  } catch {
    return false;
  }
}
