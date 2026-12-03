/** Hourly sweep of TTL-expired activity rows (24 h after registration). */
import type { Store } from "./store.js";

export const SWEEP_INTERVAL_MS = 60 * 60 * 1000;

/** Starts the sweep; returns a stop function. */
export function startSweeper(
  store: Store,
  now: () => Date,
  intervalMs = SWEEP_INTERVAL_MS
): () => void {
  const timer = setInterval(() => {
    store.deleteExpired(now()).catch(() => {
      // The next tick retries; the sweep must never crash the process.
    });
  }, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}
