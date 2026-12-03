import type { Context, Next } from "hono";
import { safeEqual, sha256 } from "./signing.js";

/**
 * `X-Install-Id` + `Authorization: Bearer <installSecret>`; trust on
 * first use — the install row is created on first sight, only the
 * sha256 of the secret is stored.
 */

export interface Installs {
  /** Returns true when the row was created (first sight). */
  ensureInstall(installId: string, secretHash: string): Promise<boolean>;
  secretHash(installId: string): Promise<string | null>;
}

export function bearerToken(header: string | undefined): string | null {
  if (!header) return null;
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  return match ? (match[1] as string) : null;
}

export function authMiddleware(installs: Installs) {
  return async (ctx: Context, next: Next) => {
    const installId = ctx.req.header("X-Install-Id");
    const secret = bearerToken(ctx.req.header("Authorization"));
    if (
      !installId ||
      !secret ||
      installId.length > 64 ||
      !/^[0-9a-fA-F-]{8,64}$/.test(installId)
    ) {
      return ctx.json({ error: "unauthorized" }, 401);
    }
    const stored = await installs.secretHash(installId);
    if (stored == null) {
      await installs.ensureInstall(installId, sha256(secret));
      ctx.set("installId", installId);
      return next();
    }
    if (!safeEqual(stored, sha256(secret))) {
      return ctx.json({ error: "unauthorized" }, 401);
    }
    ctx.set("installId", installId);
    return next();
  };
}
