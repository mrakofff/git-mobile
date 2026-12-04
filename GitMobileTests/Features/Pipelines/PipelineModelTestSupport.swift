import Foundation
import Testing

actor PipelinePollGate {
    private var calls = 0
    private var waiters: [
        UUID:
            CheckedContinuation<
                Void,
                any Error
            >
    ] = [:]

    var callCount: Int {
        calls
    }

    func wait() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (
                    continuation:
                        CheckedContinuation<
                            Void,
                            any Error
                        >
                ) in
                calls += 1
                if Task.isCancelled {
                    continuation.resume(
                        throwing: CancellationError()
                    )
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task {
                await self.cancel(id: id)
            }
        }
    }

    func advance() {
        guard
            let id = waiters.keys.first,
            let continuation =
                waiters.removeValue(forKey: id)
        else {
            return
        }
        continuation.resume()
    }

    func waitUntilCallCount(
        _ expected: Int
    ) async throws {
        // Spinning with Task.yield() does not reliably surrender the
        // actor to the waiter's continuation; sleeping between polls
        // lets the gate's queue run. A deadline turns any regression
        // that starves the waiter into a failed test instead of a
        // hung test host.
        let deadline = Date().addingTimeInterval(10)
        while calls < expected {
            if Date() > deadline {
                Issue.record(
                    "Poll gate never reached call count \(expected)"
                )
                return
            }
            try await Task.sleep(
                for: .milliseconds(50)
            )
        }
    }

    private func cancel(id: UUID) {
        waiters.removeValue(forKey: id)?
            .resume(
                throwing: CancellationError()
            )
    }
}
