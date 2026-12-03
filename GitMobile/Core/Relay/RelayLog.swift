import Foundation
import OSLog

/// Diagnostic trail of the relay chain (register, webhook, unregister).
/// Facts only: never a push token, bearer secret, hook token or the
/// full hook URL. DEBUG builds mirror each line to stdout as
/// `[relay] …` so `devicectl device process launch --console` shows it.
nonisolated enum RelayLog {
    private static let logger = Logger(
        subsystem: "com.low-skilled-developers.git-mobile",
        category: "relay"
    )

    private static let sinkLock = NSLock()
    nonisolated(unsafe) private static var sink: (@Sendable (String) -> Void)?
    nonisolated(unsafe) private static var sinkOwner: ObjectIdentifier?

    /// Test seam: receives every line instead of the system log.
    /// Lock-guarded, because lines arrive from unstructured tasks.
    /// The previous sink is released outside the lock, so its owner's
    /// deinit may call `clearSink` without deadlocking.
    static func setSink(
        owner: AnyObject,
        _ newSink: @escaping @Sendable (String) -> Void
    ) {
        let old = sinkLock.withLock { () -> (@Sendable (String) -> Void)? in
            defer {
                sink = newSink
                sinkOwner = ObjectIdentifier(owner)
            }
            return sink
        }
        withExtendedLifetime(old) {}
    }

    /// Removes the sink, but only if `owner` still owns it (a newer
    /// owner's sink must survive an older owner's deinit).
    static func clearSink(owner: AnyObject) {
        let old = sinkLock.withLock { () -> (@Sendable (String) -> Void)? in
            guard sinkOwner == ObjectIdentifier(owner) else { return nil }
            defer { sink = nil }
            return sink
        }
        withExtendedLifetime(old) {}
    }

    static func log(_ message: String) {
        let current = sinkLock.withLock { sink }
        if let current {
            current(message)
            return
        }
        logger.notice("\(message, privacy: .public)")
        #if DEBUG
            print("[relay] \(message)")
        #endif
    }

    /// Short, secret-free name of a failure, e.g. `forbidden(403)`.
    static func describe(_ error: any Error) -> String {
        switch error {
        case let error as ProviderError:
            switch error {
            case let .api(api): describe(api)
            case .sessionRenewal: "sessionRenewal"
            case let .insufficientAccess(required): "insufficientAccess(\(required))"
            }
        case let error as GitHubRESTClientError:
            switch error {
            case .invalidRequest: "invalidRequest"
            case .unauthenticated: "unauthenticated(401)"
            case .forbidden: "forbidden(403)"
            case .notFound: "notFound(404)"
            case let .http(status): "http(\(status))"
            case .rateLimited: "rateLimited(429)"
            case let .connectivity(code): "connectivity(\(code.rawValue))"
            case .cancelled: "cancelled"
            case .invalidResponse: "invalidResponse"
            case .decoding: "decoding"
            case .transport: "transport"
            }
        case let error as PipelineWebhookError:
            "\(error)"
        case let error as URLError:
            "connectivity(\(error.code.rawValue))"
        default:
            String(describing: type(of: error))
        }
    }

    private static func describe(_ error: APIError) -> String {
        switch error {
        case .invalidRequest: "invalidRequest"
        case .unauthenticated: "unauthenticated(401)"
        case .forbidden: "forbidden(403)"
        case .notFound: "notFound(404)"
        case let .validation(status): "validation(\(status))"
        case .rateLimited: "rateLimited(429)"
        case let .server(status): "server(\(status))"
        case let .http(status): "http(\(status))"
        case let .connectivity(code): "connectivity(\(code.rawValue))"
        case .cancelled: "cancelled"
        case .invalidResponse: "invalidResponse"
        case .decoding: "decoding"
        case .transport: "transport"
        }
    }
}
