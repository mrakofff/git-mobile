/**
 * Storage seam: `Store` interface with a PostgreSQL implementation
 * for production and an in-memory implementation for tests. Nothing
 * here is a Git credential: install id + secret hash, the activity push
 * token, provider + target ids, and the GitHub job state.
 */
import { Pool } from "pg";
import type { Installs } from "./auth.js";
import { emptyHookState, type HookState } from "./mapper.js";
import type { EventEnvelope, EventKind } from "./events.js";
import type { LiveSubscription } from "./fanout.js";

export type Environment = "sandbox" | "production";
export type Provider = "gitlab" | "github" | "bitbucket";

export interface NewActivity {
  installId: string;
  activityId: string;
  pushToken: string;
  environment: Environment;
  provider: Provider;
  target: Record<string, unknown>;
  attributes: Record<string, unknown>;
}

export interface ActivityRecord {
  id: number;
  installId: string;
  activityId: string;
  pushToken: string;
  environment: Environment;
  provider: Provider;
  target: Record<string, unknown>;
  attributes: Record<string, unknown>;
  createdAt: Date;
  hookState: HookState;
}

/**
 * One "All on ref / All in project" subscription. Push-to-start
 * subscriptions (`purpose: "push_to_start"`) the app syncs together
 * with its push-to-start token; live-events subscriptions
 * (`purpose: "live_events"`, `kinds` set) come from the live-events
 * registration. `target` is the project (not the pipeline) the webhook
 * lives on; `ref` null follows the whole project.
 */
export interface SubscriptionRow {
  purpose: "push_to_start" | "live_events";
  provider: Provider;
  target: Record<string, unknown>;
  ref: string | null;
  /** Live-events subscription kind filter; null for push-to-start. */
  kinds?: EventKind[] | null;
}

/** The old name for the same shape the push-to-start paths use (no
 * `purpose`/`kinds`). */
export type PushToStartSubscription = Omit<SubscriptionRow, "purpose" | "kinds">;

export interface NewStartToken {
  installId: string;
  pushToken: string;
  environment: Environment;
  subscriptions: PushToStartSubscription[];
}

export interface StartTokenRecord extends NewStartToken {
  createdAt: Date;
  /** TTL anchor: refreshed on every registration from the app. */
  updatedAt: Date;
  /** Last started pipeline per subscription target, start de-duplication. */
  started: Record<string, number>;
}

export interface Store extends Installs {
  /** Resolves to true when the row was created, false when refreshed. */
  upsertActivity(input: NewActivity): Promise<boolean>;
  deleteActivity(installId: string, activityId: string): Promise<boolean>;
  /** Non-expired rows of one install (hook matching). */
  rowsForInstall(installId: string, now: Date): Promise<ActivityRecord[]>;
  /**
   * Atomically rewrites the accumulated hook state of one row.
   * Resolves to the stored state, or null when the row is gone.
   */
  mutateHookState(
    id: number,
    fn: (state: HookState) => HookState
  ): Promise<HookState | null>;
  deleteById(id: number): Promise<void>;
  /** Sweeps TTL-expired rows; returns deleted count. */
  deleteExpired(now: Date): Promise<number>;
  /** Registers or refreshes the install's push-to-start credential. */
  upsertStartToken(input: NewStartToken): Promise<boolean>;
  deleteStartToken(installId: string): Promise<boolean>;
  /** The install's non-expired push-to-start row, if any. */
  startToken(installId: string, now: Date): Promise<StartTokenRecord | null>;
  /**
   * Marks `pipelineID` as the last started pipeline of one target;
   * resolves to true when this call was the first (the start push
   * belongs to it).
   */
  claimStart(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<boolean>;
  forgetStarted(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<void>;
  /** Sweeps TTL-expired push-to-start rows; returns deleted count. */
  deleteExpiredStartTokens(now: Date): Promise<number>;

  // Live events

  /** Appends one envelope; stamps the monotonic per-install id and
   * enforces the per-install ring buffer. Resolves to the stored event. */
  appendEvent(installId: string, event: EventEnvelope): Promise<StoredEvent>;
  /** The install's non-expired events after `afterId` (SSE catch-up). */
  eventsAfter(installId: string, afterId: number, now: Date): Promise<StoredEvent[]>;
  /** Sweep of TTL-expired events plus ring overflow. */
  deleteExpiredEvents(now: Date): Promise<number>;
  /** Replaces the install's live-events subscription list (a replace,
   * same as the push-to-start registration semantics). */
  replaceEventSubscriptions(
    installId: string,
    subscriptions: LiveSubscription[]
  ): Promise<boolean>;
  /** The install's non-expired live-events subscriptions. */
  eventSubscriptions(installId: string, now: Date): Promise<LiveSubscription[]>;
  /** Deletes the install's live-events subscriptions. */
  deleteEventSubscriptions(installId: string): Promise<boolean>;
  /** Sweeps TTL-expired live-events subscriptions. */
  deleteExpiredEventSubscriptions(now: Date): Promise<number>;
  /** Deletes everything of an install (events stay separately swept). */
  deleteInstallEvents(installId: string): Promise<void>;
}

export const ACTIVITY_TTL_MS = 24 * 60 * 60 * 1000;
/** A day-by-day app keeps refreshing its subscriptions; phone-off longer
 * than this lets the sweep drop them (a later hook answers stop anyway). */
export const START_TTL_MS = 7 * 24 * 60 * 60 * 1000;
/** Events live short: SSE reconnects catch up instead of the store
 * keeping history. The ring buffer (≤EVENTS_RING per install) bounds
 * the table further. */
export const EVENT_TTL_MS = 24 * 60 * 60 * 1000;
export const EVENTS_RING = 200;
/** Live-events subscriptions the app keeps refreshing; phone-off
 * longer than this drops them. */
export const SUBSCRIPTION_TTL_MS = 30 * 24 * 60 * 60 * 1000;

/** One appended event as the store returns it: the envelope stamped
 * with its monotonic per-install id. */
export type StoredEvent = EventEnvelope & { id: number };

export class PgStore implements Store {
  private pool: Pool;

  constructor(databaseURL: string) {
    this.pool = new Pool({ connectionString: databaseURL, max: 10 });
  }

  async close(): Promise<void> {
    await this.pool.end();
  }

  async migrate(): Promise<void> {
    await this.pool.query(`
      CREATE TABLE IF NOT EXISTS installs (
        install_id TEXT PRIMARY KEY,
        secret_hash TEXT NOT NULL,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE TABLE IF NOT EXISTS push_to_start (
        install_id TEXT PRIMARY KEY REFERENCES installs (install_id) ON DELETE CASCADE,
        push_token TEXT NOT NULL,
        environment TEXT NOT NULL,
        subscriptions JSONB NOT NULL,
        started JSONB NOT NULL DEFAULT '{}',
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE TABLE IF NOT EXISTS live_activities (
        id BIGSERIAL PRIMARY KEY,
        install_id TEXT NOT NULL,
        activity_id TEXT NOT NULL,
        push_token TEXT NOT NULL,
        environment TEXT NOT NULL,
        provider TEXT NOT NULL,
        target JSONB NOT NULL,
        attributes JSONB NOT NULL,
        hook_state JSONB NOT NULL DEFAULT '{"jobs":{}}',
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        UNIQUE (install_id, activity_id)
      );
      CREATE INDEX IF NOT EXISTS live_activities_install_idx
        ON live_activities (install_id);
      CREATE TABLE IF NOT EXISTS events (
        install_id TEXT NOT NULL,
        event_id BIGINT NOT NULL,
        kind TEXT NOT NULL,
        provider TEXT NOT NULL,
        project TEXT NOT NULL,
        envelope JSONB NOT NULL,
        occurred_at TIMESTAMPTZ NOT NULL,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        PRIMARY KEY (install_id, event_id)
      );
      CREATE INDEX IF NOT EXISTS events_install_idx ON events (install_id, event_id);
      CREATE TABLE IF NOT EXISTS subscriptions (
        install_id TEXT NOT NULL REFERENCES installs (install_id) ON DELETE CASCADE,
        subscription_id BIGSERIAL PRIMARY KEY,
        purpose TEXT NOT NULL,
        provider TEXT NOT NULL,
        target JSONB NOT NULL,
        ref TEXT,
        kinds JSONB,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX IF NOT EXISTS subscriptions_install_idx
        ON subscriptions (install_id, purpose);
      -- Pre-v4 rows kept the push-to-start list in push_to_start.subscriptions;
      -- move it once (new registrations blank that column, so no resurrection).
      INSERT INTO subscriptions (install_id, purpose, provider, target, ref)
        SELECT p.install_id, 'push_to_start', e->>'provider', e->'target', e->>'ref'
          FROM push_to_start p, jsonb_array_elements(p.subscriptions) e
         WHERE jsonb_typeof(p.subscriptions) = 'array'
           AND NOT EXISTS (
             SELECT 1 FROM subscriptions s
              WHERE s.install_id = p.install_id AND s.purpose = 'push_to_start');
      UPDATE push_to_start SET subscriptions = '[]'
       WHERE subscriptions <> '[]'::jsonb;
    `);
  }

  // Installs (auth.ts interface)

  async ensureInstall(installId: string, secretHash: string): Promise<boolean> {
    const res = await this.pool.query(
      `INSERT INTO installs (install_id, secret_hash) VALUES ($1, $2)
       ON CONFLICT (install_id) DO NOTHING`,
      [installId, secretHash]
    );
    return (res.rowCount ?? 0) > 0;
  }

  async secretHash(installId: string): Promise<string | null> {
    const res = await this.pool.query(
      `SELECT secret_hash FROM installs WHERE install_id = $1`,
      [installId]
    );
    return (res.rows[0]?.secret_hash as string) ?? null;
  }

  // Live activities

  async upsertActivity(input: NewActivity): Promise<boolean> {
    // A refresh keeps `hook_state` (the accumulated jobs) and
    // `created_at` (the TTL anchor) — only the push token and the
    // static attributes may change.
    const res = await this.pool.query(
      `INSERT INTO live_activities
         (install_id, activity_id, push_token, environment, provider,
          target, attributes)
       VALUES ($1,$2,$3,$4,$5,$6,$7)
       ON CONFLICT (install_id, activity_id) DO UPDATE SET
         push_token = EXCLUDED.push_token,
         environment = EXCLUDED.environment,
         provider = EXCLUDED.provider,
         target = EXCLUDED.target,
         attributes = EXCLUDED.attributes
       RETURNING (xmax = 0) AS inserted`,
      [
        input.installId,
        input.activityId,
        input.pushToken,
        input.environment,
        input.provider,
        JSON.stringify(input.target),
        JSON.stringify(input.attributes),
      ]
    );
    return res.rows[0]?.inserted === true;
  }

  async deleteActivity(installId: string, activityId: string): Promise<boolean> {
    const res = await this.pool.query(
      `DELETE FROM live_activities WHERE install_id = $1 AND activity_id = $2`,
      [installId, activityId]
    );
    return (res.rowCount ?? 0) > 0;
  }

  async rowsForInstall(installId: string, now: Date): Promise<ActivityRecord[]> {
    const res = await this.pool.query(
      `SELECT * FROM live_activities WHERE install_id = $1 AND created_at > $2`,
      [installId, new Date(now.getTime() - ACTIVITY_TTL_MS)]
    );
    return res.rows.map(rowToRecord);
  }

  async mutateHookState(
    id: number,
    fn: (state: HookState) => HookState
  ): Promise<HookState | null> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const res = await client.query(
        `SELECT hook_state FROM live_activities WHERE id = $1 FOR UPDATE`,
        [id]
      );
      if (res.rowCount === 0) {
        await client.query("ROLLBACK");
        return null;
      }
      const next = fn(normalizeState(res.rows[0]?.hook_state));
      await client.query(
        `UPDATE live_activities SET hook_state = $2 WHERE id = $1`,
        [id, JSON.stringify(next)]
      );
      await client.query("COMMIT");
      return next;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async deleteById(id: number): Promise<void> {
    await this.pool.query(`DELETE FROM live_activities WHERE id = $1`, [id]);
  }

  async deleteExpired(now: Date): Promise<number> {
    const res = await this.pool.query(
      `DELETE FROM live_activities WHERE created_at <= $1`,
      [new Date(now.getTime() - ACTIVITY_TTL_MS)]
    );
    return res.rowCount ?? 0;
  }

  // Push-to-start — the token itself lives in `push_to_start`, its
  // subscription list in the shared `subscriptions` table (purpose
  // `push_to_start`), rewritten atomically on every registration.

  async upsertStartToken(input: NewStartToken): Promise<boolean> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const res = await client.query(
        `INSERT INTO push_to_start
           (install_id, push_token, environment, subscriptions, started, updated_at)
         VALUES ($1,$2,$3,'[]','{}',now())
         ON CONFLICT (install_id) DO UPDATE SET
           push_token = EXCLUDED.push_token,
           environment = EXCLUDED.environment,
           subscriptions = '[]',
           updated_at = now()
         RETURNING (xmax = 0) AS inserted`,
        [input.installId, input.pushToken, input.environment]
      );
      await replaceSubscriptionRows(
        client,
        input.installId,
        "push_to_start",
        input.subscriptions.map((s) => ({ ...s, kinds: null }))
      );
      await client.query("COMMIT");
      return res.rows[0]?.inserted === true;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async deleteStartToken(installId: string): Promise<boolean> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query(
        `DELETE FROM subscriptions WHERE install_id = $1 AND purpose = 'push_to_start'`,
        [installId]
      );
      const res = await client.query(
        `DELETE FROM push_to_start WHERE install_id = $1`,
        [installId]
      );
      await client.query("COMMIT");
      return (res.rowCount ?? 0) > 0;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async startToken(installId: string, now: Date): Promise<StartTokenRecord | null> {
    const res = await this.pool.query(
      `SELECT p.*, COALESCE(
          (SELECT jsonb_agg(jsonb_build_object(
             'provider', s.provider, 'target', s.target, 'ref', s.ref)
             ORDER BY s.subscription_id)
           FROM subscriptions s
            WHERE s.install_id = p.install_id
              AND s.purpose = 'push_to_start'),
          '[]'::jsonb
        ) AS subscription_list
       FROM push_to_start p
         WHERE p.install_id = $1 AND p.updated_at > $2
         LIMIT 1`,
      [installId, new Date(now.getTime() - START_TTL_MS)]
    );
    if (!res.rows[0]) return null;
    const row = { ...res.rows[0], subscriptions: res.rows[0].subscription_list };
    delete row.subscription_list;
    return rowToStartRecord(row as Record<string, unknown>);
  }

  async claimStart(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<boolean> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query(
        `SELECT 1 FROM push_to_start WHERE install_id = $1 FOR UPDATE`,
        [installId]
      );
      const inserted = await client.query(
        `UPDATE push_to_start
           SET started = jsonb_set(started, $2, $3, true)
         WHERE install_id = $1
           AND (started ->> $4) IS DISTINCT FROM $3::text
         RETURNING 1`,
        [
          installId,
          `{${JSON.stringify(startedKey)}}`,
          String(pipelineID),
          startedKey,
        ]
      );
      await client.query("COMMIT");
      return inserted.rowCount === 1;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async forgetStarted(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<void> {
    // Only cleared when it holds this pipeline; a newer claim must win.
    await this.pool.query(
      `UPDATE push_to_start
         SET started = started - $2
         WHERE install_id = $1 AND started ->> $2 = $3`,
      [installId, startedKey, String(pipelineID)]
    );
  }

  async deleteExpiredStartTokens(now: Date): Promise<number> {
    const res = await this.pool.query(
      `DELETE FROM push_to_start WHERE updated_at <= $1`,
      [new Date(now.getTime() - START_TTL_MS)]
    );
    return res.rowCount ?? 0;
  }

  // Live events

  async appendEvent(installId: string, event: EventEnvelope): Promise<StoredEvent> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      // Per-install monotonic id: max(event_id) + 1 of this install.
      // The transaction-scoped advisory lock serializes concurrent
      // hooks of one install, so two never read the same MAX.
      await client.query(`SELECT pg_advisory_xact_lock(hashtext($1))`, [
        `events:${installId}`,
      ]);
      const stamp = await client.query(
        `INSERT INTO events (install_id, event_id, kind, provider, project,
                             envelope, occurred_at)
         VALUES ($1,
                 COALESCE((SELECT MAX(event_id) FROM events
                            WHERE install_id = $1), 0) + 1,
                 $2, $3, $4, $5, $6)
         RETURNING event_id`,
        [
          installId,
          event.kind,
          event.provider,
          event.project,
          JSON.stringify(event),
          event.occurredAt,
        ]
      );
      const id = Number(stamp.rows[0].event_id);
      // Ring buffer: keep only the newest EVENTS_RING rows per install.
      await client.query(
        `DELETE FROM events
           WHERE install_id = $1
             AND event_id NOT IN (
               SELECT event_id FROM events WHERE install_id = $1
               ORDER BY event_id DESC LIMIT $2
             )`,
        [installId, EVENTS_RING]
      );
      await client.query("COMMIT");
      return { ...event, id };
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async eventsAfter(
    installId: string,
    afterId: number,
    now: Date
  ): Promise<StoredEvent[]> {
    const res = await this.pool.query(
      `SELECT * FROM events
         WHERE install_id = $1 AND event_id > $2 AND created_at > $3
         ORDER BY event_id ASC`,
      [installId, afterId, new Date(now.getTime() - EVENT_TTL_MS)]
    );
    return res.rows.map(rowToEvent);
  }

  async deleteExpiredEvents(now: Date): Promise<number> {
    const res = await this.pool.query(
      `DELETE FROM events WHERE created_at <= $1`,
      [new Date(now.getTime() - EVENT_TTL_MS)]
    );
    return res.rowCount ?? 0;
  }

  async replaceEventSubscriptions(
    installId: string,
    subscriptions: LiveSubscription[]
  ): Promise<boolean> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const existed = await client.query(
        `SELECT 1 FROM subscriptions WHERE install_id = $1 AND purpose = 'live_events' LIMIT 1`,
        [installId]
      );
      await replaceSubscriptionRows(client, installId, "live_events", subscriptions);
      await client.query("COMMIT");
      return existed.rowCount === 0;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => {});
      throw error;
    } finally {
      client.release();
    }
  }

  async eventSubscriptions(installId: string, now: Date): Promise<LiveSubscription[]> {
    const res = await this.pool.query(
      `SELECT provider, target, ref, kinds FROM subscriptions
         WHERE install_id = $1 AND purpose = 'live_events' AND updated_at > $2
         ORDER BY subscription_id ASC`,
      [installId, new Date(now.getTime() - SUBSCRIPTION_TTL_MS)]
    );
    return res.rows.map(rowToSubscription);
  }

  async deleteEventSubscriptions(installId: string): Promise<boolean> {
    const res = await this.pool.query(
      `DELETE FROM subscriptions WHERE install_id = $1 AND purpose = 'live_events'`,
      [installId]
    );
    return (res.rowCount ?? 0) > 0;
  }

  async deleteExpiredEventSubscriptions(now: Date): Promise<number> {
    const res = await this.pool.query(
      `DELETE FROM subscriptions
         WHERE purpose = 'live_events' AND updated_at <= $1`,
      [new Date(now.getTime() - SUBSCRIPTION_TTL_MS)]
    );
    return res.rowCount ?? 0;
  }

  async deleteInstallEvents(installId: string): Promise<void> {
    await this.pool.query(`DELETE FROM events WHERE install_id = $1`, [installId]);
  }
}

/** Replaces one purpose's subscription rows inside a transaction. */
async function replaceSubscriptionRows(
  client: { query(sql: string, values?: unknown[]): Promise<{ rowCount: number | null }> },
  installId: string,
  purpose: "push_to_start" | "live_events",
  subscriptions: Array<{
    provider: string;
    target: Record<string, unknown>;
    ref?: string | null;
    kinds?: EventKind[] | null;
  }>
): Promise<void> {
  await client.query(
    `DELETE FROM subscriptions WHERE install_id = $1 AND purpose = $2`,
    [installId, purpose]
  );
  for (const s of subscriptions) {
    const kinds = "kinds" in s && s.kinds != null ? JSON.stringify(s.kinds) : null;
    await client.query(
      `INSERT INTO subscriptions (install_id, purpose, provider, target, ref, kinds)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [installId, purpose, s.provider, JSON.stringify(s.target), s.ref ?? null, kinds]
    );
  }
}

function normalizeState(value: unknown): HookState {
  const state = value as Partial<HookState> | null;
  return { ...emptyHookState(), ...(state ?? {}) };
}

function rowToRecord(r: Record<string, unknown>): ActivityRecord {
  return {
    id: Number(r.id),
    installId: r.install_id as string,
    activityId: r.activity_id as string,
    pushToken: r.push_token as string,
    environment: r.environment as Environment,
    provider: r.provider as Provider,
    target: r.target as Record<string, unknown>,
    attributes: r.attributes as Record<string, unknown>,
    createdAt: r.created_at as Date,
    hookState: normalizeState(r.hook_state),
  };
}

function rowToStartRecord(r: Record<string, unknown>): StartTokenRecord {
  return {
    installId: r.install_id as string,
    pushToken: r.push_token as string,
    environment: r.environment as Environment,
    subscriptions: (r.subscriptions as PushToStartSubscription[]) ?? [],
    createdAt: r.updated_at as Date,
    updatedAt: r.updated_at as Date,
    started: (r.started as Record<string, number>) ?? {},
  };
}

function rowToEvent(r: Record<string, unknown>): StoredEvent {
  const envelope = r.envelope as EventEnvelope;
  return { ...envelope, id: Number(r.event_id) };
}

function rowToSubscription(r: Record<string, unknown>): LiveSubscription {
  return {
    provider: r.provider as LiveSubscription["provider"],
    target: r.target as unknown as Record<string, unknown>,
    ref: (r.ref as string | null) ?? null,
    kinds: (r.kinds as LiveSubscription["kinds"] | null) ?? null,
  };
}

/** In-memory store for tests. Same shapes, no SQL. */
export class MemoryStore implements Store {
  installsData = new Map<string, { secretHash: string }>();
  activities = new Map<string, ActivityRecord>();
  /** Push-to-start credential per install (its `subscriptions` field is
   * ignored; the list lives in `subscriptionRows`). */
  startTokens = new Map<string, Omit<StartTokenRecord, "subscriptions">>();
  /** Shared subscription table: per install, per purpose. */
  subscriptionRows = new Map<
    string,
    Map<"push_to_start" | "live_events", { rows: Array<Omit<SubscriptionRow, "purpose">>; updatedAt: Date }>
  >();
  private nextId = 1;
  /** Test seam: the clock `createdAt`/`updatedAt` are stamped with. */
  clock: () => Date = () => new Date();

  private subscriptionsOf(
    installId: string,
    purpose: "push_to_start" | "live_events"
  ): { rows: Array<Omit<SubscriptionRow, "purpose">>; updatedAt: Date } | null {
    const byPurpose = this.subscriptionRows.get(installId);
    return byPurpose?.get(purpose) ?? null;
  }

  private setSubscriptions(
    installId: string,
    purpose: "push_to_start" | "live_events",
    rows: Array<Omit<SubscriptionRow, "purpose">>
  ): void {
    const byPurpose = this.subscriptionRows.get(installId) ?? new Map();
    byPurpose.set(purpose, { rows, updatedAt: this.clock() });
    this.subscriptionRows.set(installId, byPurpose);
  }

  private deleteSubscriptionsOf(
    installId: string,
    purpose: "push_to_start" | "live_events"
  ): boolean {
    const byPurpose = this.subscriptionRows.get(installId);
    if (!byPurpose) return false;
    const existed = byPurpose.delete(purpose);
    if (byPurpose.size === 0) this.subscriptionRows.delete(installId);
    return existed;
  }

  async ensureInstall(installId: string, secretHash: string): Promise<boolean> {
    if (this.installsData.has(installId)) return false;
    this.installsData.set(installId, { secretHash });
    return true;
  }

  async secretHash(installId: string): Promise<string | null> {
    return this.installsData.get(installId)?.secretHash ?? null;
  }

  async upsertActivity(input: NewActivity): Promise<boolean> {
    const key = `${input.installId}/${input.activityId}`;
    const existing = this.activities.get(key);
    if (existing) {
      Object.assign(existing, {
        pushToken: input.pushToken,
        environment: input.environment,
        provider: input.provider,
        target: input.target,
        attributes: input.attributes,
      });
      return false;
    }
    this.activities.set(key, {
      id: this.nextId++,
      installId: input.installId,
      activityId: input.activityId,
      pushToken: input.pushToken,
      environment: input.environment,
      provider: input.provider,
      target: input.target,
      attributes: input.attributes,
      createdAt: this.clock(),
      hookState: emptyHookState(),
    });
    return true;
  }

  async deleteActivity(installId: string, activityId: string): Promise<boolean> {
    return this.activities.delete(`${installId}/${activityId}`);
  }

  async rowsForInstall(installId: string, now: Date): Promise<ActivityRecord[]> {
    return [...this.activities.values()].filter(
      (a) =>
        a.installId === installId &&
        now.getTime() - a.createdAt.getTime() < ACTIVITY_TTL_MS
    );
  }

  async mutateHookState(
    id: number,
    fn: (state: HookState) => HookState
  ): Promise<HookState | null> {
    for (const a of this.activities.values()) {
      if (a.id === id) {
        a.hookState = fn(a.hookState);
        return a.hookState;
      }
    }
    return null;
  }

  async deleteById(id: number): Promise<void> {
    for (const [k, a] of this.activities) {
      if (a.id === id) this.activities.delete(k);
    }
  }

  async deleteExpired(now: Date): Promise<number> {
    let n = 0;
    for (const [k, a] of this.activities) {
      if (now.getTime() - a.createdAt.getTime() >= ACTIVITY_TTL_MS) {
        this.activities.delete(k);
        n += 1;
      }
    }
    return n;
  }

  async upsertStartToken(input: NewStartToken): Promise<boolean> {
    const existing = this.startTokens.get(input.installId);
    const now = this.clock();
    if (existing) {
      Object.assign(existing, {
        pushToken: input.pushToken,
        environment: input.environment,
        updatedAt: now,
      });
    } else {
      this.startTokens.set(input.installId, {
        installId: input.installId,
        pushToken: input.pushToken,
        environment: input.environment,
        createdAt: now,
        updatedAt: now,
        started: {},
      });
    }
    this.setSubscriptions(
      input.installId,
      "push_to_start",
      input.subscriptions.map((s) => ({ ...s, kinds: null }))
    );
    return !existing;
  }

  async deleteStartToken(installId: string): Promise<boolean> {
    this.deleteSubscriptionsOf(installId, "push_to_start");
    return this.startTokens.delete(installId);
  }

  async startToken(installId: string, now: Date): Promise<StartTokenRecord | null> {
    const row = this.startTokens.get(installId);
    if (!row || now.getTime() - row.updatedAt.getTime() >= START_TTL_MS) {
      return null;
    }
    const subs = this.subscriptionsOf(installId, "push_to_start");
    if (!subs || now.getTime() - subs.updatedAt.getTime() >= START_TTL_MS) {
      return null;
    }
    return {
      ...row,
      subscriptions: subs.rows.map((s) => ({
        provider: s.provider,
        target: s.target,
        ref: s.ref,
      })),
    };
  }

  async claimStart(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<boolean> {
    const row = this.startTokens.get(installId);
    if (!row) return false;
    if (row.started[startedKey] === pipelineID) return false;
    row.started[startedKey] = pipelineID;
    return true;
  }

  forgetStarted(
    installId: string,
    startedKey: string,
    pipelineID: number
  ): Promise<void> {
    const row = this.startTokens.get(installId);
    if (row && row.started[startedKey] === pipelineID) {
      delete row.started[startedKey];
    }
    return Promise.resolve();
  }

  async deleteExpiredStartTokens(now: Date): Promise<number> {
    let n = 0;
    for (const [k, row] of this.startTokens) {
      if (now.getTime() - row.updatedAt.getTime() >= START_TTL_MS) {
        this.startTokens.delete(k);
        this.deleteSubscriptionsOf(k, "push_to_start");
        n += 1;
      }
    }
    return n;
  }

  // Live events

  events = new Map<string, { envelope: EventEnvelope; id: number; createdAt: Date }>();
  private nextEventId = new Map<string, number>();

  async appendEvent(installId: string, event: EventEnvelope): Promise<StoredEvent> {
    const n = (this.nextEventId.get(installId) ?? 0) + 1;
    this.nextEventId.set(installId, n);
    const stored = { envelope: event, id: n, createdAt: this.clock() };
    this.events.set(`${installId}/${n}`, stored);
    // Ring buffer.
    const own = [...this.events.entries()].filter(([k]) =>
      k.startsWith(`${installId}/`)
    );
    if (own.length > EVENTS_RING) {
      for (const [k] of own.sort((a, b) => a[1].id - b[1].id).slice(0, own.length - EVENTS_RING)) {
        this.events.delete(k);
      }
    }
    return { ...event, id: n };
  }

  async eventsAfter(installId: string, afterId: number, now: Date): Promise<StoredEvent[]> {
    return [...this.events.entries()]
      .filter(([k]) => k.startsWith(`${installId}/`))
      .map(([, e]) => e)
      .filter((e) => e.id > afterId)
      .filter((e) => now.getTime() - e.createdAt.getTime() < EVENT_TTL_MS)
      .sort((a, b) => a.id - b.id)
      .map((e) => ({ ...e.envelope, id: e.id }));
  }

  async deleteExpiredEvents(now: Date): Promise<number> {
    let n = 0;
    for (const [k, e] of this.events) {
      if (now.getTime() - e.createdAt.getTime() >= EVENT_TTL_MS) {
        this.events.delete(k);
        n += 1;
      }
    }
    return n;
  }

  async replaceEventSubscriptions(
    installId: string,
    subscriptions: LiveSubscription[]
  ): Promise<boolean> {
    const existed = this.subscriptionsOf(installId, "live_events") != null;
    this.setSubscriptions(
      installId,
      "live_events",
      subscriptions.map((s) => ({ ...s, ref: s.ref ?? null }))
    );
    return !existed;
  }

  async eventSubscriptions(installId: string, now: Date): Promise<LiveSubscription[]> {
    const subs = this.subscriptionsOf(installId, "live_events");
    if (!subs || now.getTime() - subs.updatedAt.getTime() >= SUBSCRIPTION_TTL_MS) {
      return [];
    }
    return subs.rows.map((s) => ({
      provider: s.provider,
      target: s.target,
      ref: s.ref,
      kinds: s.kinds,
    }));
  }

  async deleteEventSubscriptions(installId: string): Promise<boolean> {
    return this.deleteSubscriptionsOf(installId, "live_events");
  }

  async deleteExpiredEventSubscriptions(now: Date): Promise<number> {
    let n = 0;
    for (const [installId, byPurpose] of this.subscriptionRows) {
      const subs = byPurpose.get("live_events");
      if (subs && now.getTime() - subs.updatedAt.getTime() >= SUBSCRIPTION_TTL_MS) {
        byPurpose.delete("live_events");
        if (byPurpose.size === 0) this.subscriptionRows.delete(installId);
        n += 1;
      }
    }
    return n;
  }

  async deleteInstallEvents(installId: string): Promise<void> {
    for (const k of [...this.events.keys()]) {
      if (k.startsWith(`${installId}/`)) this.events.delete(k);
    }
    this.nextEventId.delete(installId);
  }
}
