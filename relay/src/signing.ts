/**
 * Everything the relay knows about secrets: the install secret hash
 * (auth) and the per-install webhook token. The token is NOT a Git
 * credential — it is derived from the server's HOOK_SECRET and the
 * install id, handed to the app through the register response and
 * configured on the Git host as the webhook secret.
 */
import crypto from "node:crypto";

export function sha256(value: string): string {
  return crypto.createHash("sha256").update(value, "utf8").digest("hex");
}

/** `HMAC-SHA256(HOOK_SECRET, "hook:" + installId)`, base64url. */
export function hookToken(hookSecret: string, installId: string): string {
  return crypto
    .createHmac("sha256", hookSecret)
    .update(`hook:${installId}`, "utf8")
    .digest("base64url");
}

/** Constant-time string equality (length leak only). */
export function safeEqual(a: string, b: string): boolean {
  const ab = Buffer.from(a, "utf8");
  const bb = Buffer.from(b, "utf8");
  return ab.length === bb.length && crypto.timingSafeEqual(ab, bb);
}

/** GitLab: `X-Gitlab-Token` carries the configured secret verbatim. */
export function verifyGitLabToken(
  header: string | undefined,
  expectedToken: string
): boolean {
  return header != null && safeEqual(header, expectedToken);
}

/**
 * GitHub: `X-Hub-Signature-256: sha256=<hex HMAC-SHA256(secret, raw body)>`.
 */
export function verifyGitHubSignature(
  header: string | undefined,
  rawBody: Uint8Array,
  secret: string
): boolean {
  if (!header) return false;
  const expected =
    "sha256=" +
    crypto.createHmac("sha256", secret).update(rawBody).digest("hex");
  return safeEqual(header, expected);
}
