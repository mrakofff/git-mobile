/** Runtime configuration. Fails fast on missing secrets at boot. */

export interface Config {
  port: number;
  databaseURL: string;
  /** Server key the per-install webhook tokens are derived from. */
  hookSecret: string;
  apns: {
    keyP8: string; // PEM body
    keyId: string;
    teamId: string;
  } | null;
  /** Deterministic clock seam for tests. */
  now: () => Date;
}

export const MIN_HOOK_SECRET_LENGTH = 32;

function required(env: string, source: NodeJS.ProcessEnv): string {
  const value = source[env];
  if (!value) throw new Error(`Missing env ${env}`);
  return value;
}

export function loadConfig(
  env: NodeJS.ProcessEnv = process.env,
  now: () => Date = () => new Date()
): Config {
  const hookSecret = required("HOOK_SECRET", env);
  if (hookSecret.length < MIN_HOOK_SECRET_LENGTH) {
    throw new Error(
      `HOOK_SECRET must be at least ${MIN_HOOK_SECRET_LENGTH} characters`
    );
  }
  const apnsKey = env.APNS_KEY_P8;
  return {
    port: Number(env.PORT ?? 8080),
    databaseURL: required("DATABASE_URL", env),
    hookSecret,
    apns:
      apnsKey && env.APNS_KEY_ID && env.APNS_TEAM_ID
        ? {
            keyP8: Buffer.from(apnsKey, "base64").toString("utf8"),
            keyId: env.APNS_KEY_ID,
            teamId: env.APNS_TEAM_ID,
          }
        : null,
    now,
  };
}
