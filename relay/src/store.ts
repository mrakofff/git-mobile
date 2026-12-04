/**
 * Storage seam: `Store` interface with a PostgreSQL implementation
 * for production and an in-memory implementation for tests. Nothing
 * here is a Git credential: install id + secret hash, the activity push
 * token, provider + target ids, and the GitHub job state.
 */
import { Pool } from "pg";
import type { Installs } from "./auth.js";
import { emptyHookState, type HookState } from "./mapper.js";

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
 * One "All on ref / All in project" subscription the app syncs together
 * with its push-to-start token. `target` is the project (not the
 * pipeline) the webhook lives on; `ref` null follows the whole project.
 */
export interface PushToStartSubscription {
  provider: Provider;
  target: Record<string, unknown>;
  ref: string | null;
}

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
}

export const ACTIVITY_TTL_MS = 24 * 60 * 60 * 1000;
/** A day-by-day app keeps refreshing its subscriptions; phone-off longer
 * than this lets the sweep drop them (a later hook answers stop anyway). */
export const START_TTL_MS = 7 * 24 * 60 * 60 * 1000;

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

  // Push-to-start

  async upsertStartToken(input: NewStartToken): Promise<boolean> {
    const res = await this.pool.query(
      `INSERT INTO push_to_start
         (install_id, push_token, environment, subscriptions, started, updated_at)
       VALUES ($1,$2,$3,$4,'{}',now())
       ON CONFLICT (install_id) DO UPDATE SET
         push_token = EXCLUDED.push_token,
         environment = EXCLUDED.environment,
         subscriptions = EXCLUDED.subscriptions,
         started = EXCLUDED.started,
         updated_at = now()
       RETURNING (xmax = 0) AS inserted`,
      [
        input.installId,
        input.pushToken,
        input.environment,
        JSON.stringify(input.subscriptions),
      ]
    );
    return res.rows[0]?.inserted === true;
  }

  async deleteStartToken(installId: string): Promise<boolean> {
    const res = await this.pool.query(
      `DELETE FROM push_to_start WHERE install_id = $1`,
      [installId]
    );
    return (res.rowCount ?? 0) > 0;
  }

  async startToken(installId: string, now: Date): Promise<StartTokenRecord | null> {
    const res = await this.pool.query(
      `SELECT * FROM push_to_start
         WHERE install_id = $1 AND updated_at > $2
         LIMIT 1`,
      [installId, new Date(now.getTime() - START_TTL_MS)]
    );
    return res.rows[0] ? rowToStartRecord(res.rows[0]) : null;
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

/** In-memory store for tests. Same shapes, no SQL. */
export class MemoryStore implements Store {
  installsData = new Map<string, { secretHash: string }>();
  activities = new Map<string, ActivityRecord>();
  startTokens = new Map<string, StartTokenRecord>();
  private nextId = 1;
  /** Test seam: the clock `createdAt`/`updatedAt` are stamped with. */
  clock: () => Date = () => new Date();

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
        subscriptions: input.subscriptions,
        updatedAt: now,
      });
      return false;
    }
    this.startTokens.set(input.installId, {
      installId: input.installId,
      pushToken: input.pushToken,
      environment: input.environment,
      subscriptions: input.subscriptions,
      createdAt: now,
      updatedAt: now,
      started: {},
    });
    return true;
  }

  async deleteStartToken(installId: string): Promise<boolean> {
    return this.startTokens.delete(installId);
  }

  async startToken(installId: string, now: Date): Promise<StartTokenRecord | null> {
    const row = this.startTokens.get(installId);
    if (!row || now.getTime() - row.updatedAt.getTime() >= START_TTL_MS) {
      return null;
    }
    return row;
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
        n += 1;
      }
    }
    return n;
  }
}
