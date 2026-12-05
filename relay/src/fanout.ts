/**
 * Live events fanout: which of an install's stored subscriptions
 * should receive an envelope. The store is the source of truth for
 * subscriptions, this module is the pure matching plus the dispatch
 * seam for the future consumers (SSE in a follow-up, alert APNs
 * later).
 */
import type { EventEnvelope } from "./events.js";
import type { Provider, SubscriptionRow } from "./store.js";
import { targetKey } from "./pushtostart.js";

/**
 * A subscription in the shared `subscriptions` table: matching is by
 * project, never by single entities. `target` is the provider-nested
 * project object from the registration (same shape as the push-to-start
 * subscription target); `kinds` null/empty means the kind filter is
 * off; project keys are compared as `targetKey(target)` (`gitlab:7`,
 * `github:acme/web`).
 */
export type LiveSubscription = Pick<SubscriptionRow, "provider" | "target" | "ref" | "kinds"> & {
  provider: Provider;
};

/** The subscriptions one envelope should reach, in stored order. */
export function subscribersFor(
  subscriptions: LiveSubscription[],
  event: EventEnvelope
): LiveSubscription[] {
  return subscriptions.filter(
    (s) =>
      s.provider === event.provider &&
      targetKey(s) === event.project &&
      (s.ref == null || s.ref === event.entity.ref) &&
      (!s.kinds || s.kinds.length === 0 || s.kinds.includes(event.kind))
  );
}

/**
 * The delivery seam: consumers (SSE stream, alert push) subscribe and
 * every fanout dispatch reaches them. Today nothing subscribes — the
 * hook path only dispatches, so the wiring later is a `subscribe`
 * call, not a hook rewrite.
 */
export interface Fanout {
  subscribe(
    receive: (installId: string, event: EventEnvelope & { id: number }) => void
  ): () => void;
  dispatch(installId: string, event: EventEnvelope & { id: number }): void;
}

export function createFanout(): Fanout {
  const receivers = new Set<
    (installId: string, event: EventEnvelope & { id: number }) => void
  >();
  return {
    subscribe(receive) {
      receivers.add(receive);
      return () => {
        receivers.delete(receive);
      };
    },
    dispatch(installId, event) {
      for (const receive of receivers) {
        try {
          receive(installId, event);
        } catch {
          // A broken consumer must not break the webhook path.
        }
      }
    },
  };
}
