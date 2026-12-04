/**
 * APNs Live Activity client: HTTP/2 with a signed ES256 provider
 * token, renewing it shortly before its 1 h expiry.
 */
import { SignJWT, importPKCS8 } from "jose";
import type { ContentState } from "./mapper.js";

export const LIVE_ACTIVITY_TOPIC =
  "com.low-skilled-developers.git-mobile.push-type.liveactivity";
export const STALE_AFTER_SECONDS = 120;
export const DISMISSAL_AFTER_SECONDS = 15 * 60;

export interface ApnsConfig {
  keyP8: string;
  keyId: string;
  teamId: string;
}

export interface ApnsResult {
  ok: boolean;
  /** 410 Unregistered / UnregisteredForLiveActivities, 400 BadDeviceToken. */
  unregistered: boolean;
  status: number;
  reason?: string;
  /** `apns-id` response header, for correlating with Apple. */
  apnsId?: string;
}

export interface PushMessage {
  environment: "sandbox" | "production";
  pushToken: string;
  activityId: string;
  /** start (push-to-start token) | update | end */
  event: "start" | "update" | "end";
  contentState: ContentState;
  /** High priority for finals/status changes, 5 for progress-only. */
  priority: 5 | 10;
  now: Date;
}

/**
 * What a start push carries besides the content state: the static
 * attributes the popped-up activity is created from, keyed by the
 * attributes type the Live Activity extension declares.
 */
export interface StartAttributes {
  attributesType: string;
  attributes: Record<string, unknown>;
}

export interface StartPushMessage extends StartAttributes {
  environment: "sandbox" | "production";
  pushToken: string;
  contentState: ContentState;
  /** Start pushes are always loud. */
  priority: 10;
  now: Date;
}

export function buildPayload(msg: PushMessage): Record<string, unknown> {
  const aps: Record<string, unknown> = {
    timestamp: Math.floor(msg.now.getTime() / 1000),
    event: msg.event,
    "content-state": encodeContentState(msg.contentState),
    "stale-date": Math.floor(
      (msg.now.getTime() + STALE_AFTER_SECONDS * 1000) / 1000
    ),
  };
  if (msg.event === "end") {
    aps["dismissal-date"] = Math.floor(
      (msg.now.getTime() + DISMISSAL_AFTER_SECONDS * 1000) / 1000
    );
  }
  return { aps };
}

/**
 * Push-to-start: `event: start`, no `activityId` in the request — the
 * activity does not exist yet. The payload must carry `attributes-type`
 * and `attributes` or iOS discards the start.
 */
export function buildStartPayload(msg: StartPushMessage): Record<string, unknown> {
  return {
    aps: {
      timestamp: Math.floor(msg.now.getTime() / 1000),
      event: "start",
      "attributes-type": msg.attributesType,
      attributes: msg.attributes,
      "content-state": encodeContentState(msg.contentState),
      "stale-date": Math.floor(
        (msg.now.getTime() + STALE_AFTER_SECONDS * 1000) / 1000
      ),
    },
  };
}

/** Numbers 0…6 for stage status; omit nulls; stay under 4 KB. */
export function encodeContentState(state: ContentState): Record<string, unknown> {
  const out: Record<string, unknown> = {
    status: state.status,
    stages: state.stages.map((s) => ({
      name: s.name,
      status: typeof s.status === "number" ? s.status : STAGE_NUMBER[s.status as string],
      done: s.done,
      total: s.total,
    })),
    hiddenStages: state.hiddenStages,
    stagesDone: state.stagesDone,
    stagesTotal: state.stagesTotal,
    completedJobs: state.completedJobs,
    totalJobs: state.totalJobs,
  };
  if (state.stage != null) out.stage = state.stage;
  if (state.startedAt != null) out.startedAt = state.startedAt;
  if (state.duration != null) out.duration = state.duration;
  return out;
}

const STAGE_NUMBER: Record<string, number> = {
  pending: 0,
  running: 1,
  passed: 2,
  failed: 3,
  canceled: 4,
  manual: 5,
  skipped: 6,
};

export class ApnsClient {
  private token: string | null = null;
  private tokenExpiry = 0;

  constructor(
    private readonly config: ApnsConfig,
    private readonly http: ApnsHttp,
    /** Seam for tests: a real ES256 key or a fake JWT producer. */
    private readonly signJWT: (
      header: { alg: "ES256"; kid: string },
      claims: { iss: string; iat: number; exp: number }
    ) => Promise<string> = defaultSignJWT(config)
  ) {}

  async send(msg: PushMessage): Promise<ApnsResult> {
    return this.post(msg.environment, msg.pushToken, buildPayload(msg), msg.priority);
  }

  /** Sends a push-to-start (`event: start` with the static attributes). */
  async sendStart(msg: StartPushMessage): Promise<ApnsResult> {
    return this.post(msg.environment, msg.pushToken, buildStartPayload(msg), msg.priority);
  }

  private async post(
    environment: "sandbox" | "production",
    pushToken: string,
    payload: Record<string, unknown>,
    priority: number
  ): Promise<ApnsResult> {
    const host =
      environment === "sandbox"
        ? "api.sandbox.push.apple.com"
        : "api.push.apple.com";
    const jwt = await this.providerToken(msgNow(payload));
    const res = await this.http.request(
      { host, port: 443 },
      "POST",
      `/3/device/${pushToken}`,
      {
        authorization: `bearer ${jwt}`,
        "apns-topic": LIVE_ACTIVITY_TOPIC,
        "apns-push-type": "liveactivity",
        "apns-priority": String(priority),
        "apns-expiration": "0",
      },
      payload
    );
    if (res.status === 200 || res.status === 202) {
      return { ok: true, unregistered: false, status: res.status, apnsId: res.apnsId };
    }
    const reason =
      (res.json as { reason?: string } | null)?.reason ?? undefined;
    const unregistered =
      res.status === 410 ||
      (res.status === 400 &&
        (reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic"));
    return { ok: false, unregistered, status: res.status, reason, apnsId: res.apnsId };
  }

  private async providerToken(now: Date): Promise<string> {
    if (this.token && now.getTime() < this.tokenExpiry) {
      return this.token;
    }
    const issuedAt = Math.floor(now.getTime() / 1000);
    this.token = await this.signJWT(
      { alg: "ES256", kid: this.config.keyId },
      { iss: this.config.teamId, iat: issuedAt, exp: issuedAt + 45 * 60 }
    );
    this.tokenExpiry = (issuedAt + 30 * 60) * 1000;
    return this.token;
  }
}

/** Real signing against the configured P8 (decoded to PEM in config). */
function defaultSignJWT(
  config: ApnsConfig
): (
  header: { alg: "ES256"; kid: string },
  claims: { iss: string; iat: number; exp: number }
) => Promise<string> {
  let key: Awaited<ReturnType<typeof importPKCS8>> | null = null;
  return async (header, claims) => {
    if (!key) {
      key = await importPKCS8(config.keyP8, "ES256");
    }
    return await new SignJWT({})
      .setProtectedHeader({ alg: header.alg, kid: header.kid })
      .setIssuer(claims.iss)
      .setIssuedAt(claims.iat)
      .setExpirationTime(claims.exp)
      .sign(key);
  };
}

/** The `timestamp` the payload carries, so tests can pin the clock. */
function msgNow(payload: Record<string, unknown>): Date {
  const seconds = (payload.aps as { timestamp?: number }).timestamp ?? 0;
  return new Date(seconds * 1000);
}

export interface ApnsHttp {
  request(
    addr: { host: string; port: number },
    method: string,
    path: string,
    headers: Record<string, string>,
    body: Record<string, unknown>
  ): Promise<{ status: number; json: unknown; apnsId?: string }>;
}

/** Real HTTP/2 transport; constructed lazily so tests never touch it. */
export class Http2ApnsHttp implements ApnsHttp {
  private session: import("node:http2").ClientHttp2Session | null = null;
  private sessionHost: string | null = null;

  async request(
    addr: { host: string; port: number },
    method: string,
    path: string,
    headers: Record<string, string>,
    body: Record<string, unknown>
  ): Promise<{ status: number; json: unknown; apnsId?: string }> {
    const h2 = await import("node:http2");
    if (!this.session || this.sessionHost !== addr.host || this.session.closed) {
      this.session?.close();
      this.session = h2.connect(`https://${addr.host}`, {
        peerMaxConcurrentStreams: 100,
      });
      this.sessionHost = addr.host;
    }
    const session = this.session as import("node:http2").ClientHttp2Session;
    return await new Promise((resolve, reject) => {
      let stream: import("node:http2").ClientHttp2Stream | null = null;
      const timeout = setTimeout(() => {
        stream?.close();
        reject(new Error("APNs request timeout"));
      }, 10_000);
      stream = session.request({
        [h2.constants.HTTP2_HEADER_METHOD]: method,
        [h2.constants.HTTP2_HEADER_PATH]: path,
        [h2.constants.HTTP2_HEADER_AUTHORITY]: addr.host,
        [h2.constants.HTTP2_HEADER_CONTENT_TYPE]: "application/json",
        ...headers,
      });
      stream.setEncoding("utf8");
      let data = "";
      stream.on("response", (responseHeaders) => {
        const rawStatus = responseHeaders[":status"];
        const status =
          typeof rawStatus === "string"
            ? Number.parseInt(rawStatus, 10)
            : Array.isArray(rawStatus)
              ? Number.parseInt(String(rawStatus[0]), 10)
              : 0;
        const rawId = responseHeaders["apns-id"];
        const apnsId = Array.isArray(rawId) ? rawId[0] : rawId;
        stream.on("data", (chunk) => (data += chunk));
        stream.on("end", () => {
          clearTimeout(timeout);
          let json: unknown = null;
          try {
            json = data ? JSON.parse(data) : null;
          } catch {
            json = null;
          }
          resolve({ status, json, apnsId });
        });
      });
      stream.on("error", (error) => {
        clearTimeout(timeout);
        reject(error);
      });
      stream.end(JSON.stringify(body));
    });
  }

  close(): void {
    this.session?.close();
    this.session = null;
  }
}
