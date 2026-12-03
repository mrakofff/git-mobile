/**
 * One-line operational logging. Lines carry facts only: never headers,
 * bodies, push tokens, bearer secrets or the `:hookToken` path segment.
 * Injectable (default: console) so tests can capture the lines.
 */
export type Logger = (line: string) => void;

export const consoleLogger: Logger = (line) => console.log(`[relay] ${line}`);

/** Printable, short and single-line: safe for attacker-controlled input. */
export function sanitize(value: string | undefined | null, max = 40): string {
  if (!value) return "-";
  return value.replace(/[^\w .:/-]/g, "?").slice(0, max);
}

/** First 8 characters of an install id (enough to correlate, not to replay). */
export function installId8(installId: string | undefined | null): string {
  return sanitize(installId, 8);
}

/**
 * Path as it may appear in a log: everything after `/v1/hooks/` is
 * collapsed to `<installId8>/***` (the token segment is a credential).
 */
export function redactPath(path: string): string {
  const hooks = /^\/v1\/hooks\/([^/]*)/.exec(path);
  if (hooks) return `/v1/hooks/${installId8(hooks[1])}/***`;
  return sanitize(path, 100);
}
