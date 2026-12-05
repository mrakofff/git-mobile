/** Hourly sweep of TTL-expired rows: activity rows 24 h after
 * registration, push-to-start rows 7 days after the last sync,
 * live events 24 h after creation and live-event subscriptions
 * 30 days after the last sync. */
import { consoleLogger, type Logger } from "./logger.js";
import type { Store } from "./store.js";

export const SWEEP_INTERVAL_MS = 60 * 60 * 1000;

/** Starts the sweep; returns a stop function. */
export function startSweeper(
  store: Store,
  now: () => Date,
  intervalMs = SWEEP_INTERVAL_MS,
  log: Logger = consoleLogger
): () => void {
  const timer = setInterval(() => {
    store
      .deleteExpired(now())
      .then((deleted) => log(`sweep ttl_deleted=${deleted}`))
      .catch((error: unknown) => {
        // The next tick retries; the sweep must never crash the process.
        log(`sweep failed error=${error instanceof Error ? error.name : "unknown"}`);
      });
    store
      .deleteExpiredStartTokens(now())
      .then((deleted) => log(`sweep start_ttl_deleted=${deleted}`))
      .catch((error: unknown) => {
        log(`sweep failed error=${error instanceof Error ? error.name : "unknown"}`);
      });
    store
      .deleteExpiredEvents(now())
      .then((deleted) => log(`sweep event_ttl_deleted=${deleted}`))
      .catch((error: unknown) => {
        log(`sweep failed error=${error instanceof Error ? error.name : "unknown"}`);
      });
    store
      .deleteExpiredEventSubscriptions(now())
      .then((deleted) => log(`sweep event_sub_ttl_deleted=${deleted}`))
      .catch((error: unknown) => {
        log(`sweep failed error=${error instanceof Error ? error.name : "unknown"}`);
      });
  }, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}
