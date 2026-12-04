import crypto from "node:crypto";
import type { ApnsClient, PushMessage } from "../src/apns.js";
import { hookToken } from "../src/signing.js";

export const HOOK_SECRET = "test-hook-secret-test-hook-secret-0123";
export const INSTALL_ID = "11111111-1111-4111-8111-111111111111";

/** Records pushes; `result` shapes the APNs answer. */
export class FakeApns {
  sent: Array<PushMessage & { attributesType?: string; attributes?: unknown }> = [];
  unregistered = false;
  async send(msg: PushMessage) {
    this.sent.push(msg);
    return { ok: !this.unregistered, unregistered: this.unregistered, status: 200 };
  }
  async sendStart(
    msg: PushMessage & { attributesType: string; attributes: unknown }
  ) {
    this.sent.push(msg);
    return { ok: !this.unregistered, unregistered: this.unregistered, status: 200 };
  }
  asClient(): ApnsClient {
    return this as unknown as ApnsClient;
  }
}

export function installToken(installId = INSTALL_ID): string {
  return hookToken(HOOK_SECRET, installId);
}

export function githubSignature(body: string, secret: string): string {
  return "sha256=" + crypto.createHmac("sha256", secret).update(body).digest("hex");
}
