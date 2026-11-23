import Foundation

nonisolated enum GitHubDeviceFlowError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case missingClientID
    case invalidURL
    case unsupportedResponse
    case connectivity(URLError.Code)
    case cancelled
    case server(statusCode: Int)
    case transport

    var description: String {
        switch self {
        case .missingClientID:
            "Enter the GitHub OAuth Client ID."
        case .invalidURL:
            "\(AppBranding.appName) could not build the GitHub sign-in URL."
        case .unsupportedResponse:
            "GitHub returned a sign-in response that \(AppBranding.appName) could not read."
        case let .connectivity(code):
            GitLabAPIError.connectivity(code).description
        case .cancelled:
            "GitHub sign-in was cancelled."
        case let .server(statusCode):
            "GitHub's sign-in service is temporarily unavailable (HTTP \(statusCode))."
        case .transport:
            "The GitHub sign-in request could not be completed."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

/// One outcome of a single token-polling round; the caller owns the
/// sleep/interval loop so it stays deterministic in tests. The token
/// rides in the GitLab credential envelope the session layer stores.
nonisolated enum GitHubDeviceFlowPollOutcome: Equatable, Sendable {
    case pending
    case slowDown(minimumInterval: Int)
    case denied
    case expired
    case token(GitLabCredential)
}

/// Codes issued by `POST /login/device/code`, plus the polling cadence.
nonisolated struct GitHubDeviceFlowSession: Equatable, Sendable {
    let deviceCode: String
    let userCode: String
    let verificationURI: URL
    let expiresAt: Date
    let minimumPollingInterval: TimeInterval

    init(
        deviceCode: String,
        userCode: String,
        verificationURI: URL,
        expiresIn: Int,
        interval: Int
    ) {
        self.deviceCode = deviceCode
        self.userCode = userCode
        self.verificationURI = verificationURI
        self.expiresAt = Date().addingTimeInterval(
            TimeInterval(expiresIn)
        )
        self.minimumPollingInterval = TimeInterval(interval)
    }
}

nonisolated protocol GitHubDeviceFlowOperating: Sendable {
    func start(
        host: GitHubHost,
        clientID: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowSession

    func poll(
        host: GitHubHost,
        clientID: String,
        deviceCode: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowPollOutcome
}

/// GitHub Device Flow client over the host-agnostic HTTP transport.
/// The polling loop (sleep cadence, slow_down adjustments) lives in
/// the sign-in model, keeping this client testable one round at a time.
nonisolated struct GitHubDeviceFlowClient<Transport>:
    GitHubDeviceFlowOperating,
    Sendable
where Transport: GitLabHTTPTransport {
    private let transport: Transport

    init(transport: Transport) {
        self.transport = transport
    }

    @concurrent
    func start(
        host: GitHubHost,
        clientID: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowSession {
        let configuration: GitHubDeviceFlowConfiguration
        do {
            configuration = try GitHubDeviceFlowConfiguration(
                host: host,
                clientID: clientID
            )
        } catch {
            throw Self.configurationFailure(error)
        }

        let request: URLRequest
        do {
            request = try configuration.deviceCodeRequest()
        } catch {
            throw Self.configurationFailure(error)
        }

        let data = try await perform(request)
        let response = try decode(GitHubDeviceCodeResponse.self, from: data)
        guard
            !response.deviceCode.isEmpty,
            !response.userCode.isEmpty,
            response.expiresIn > 0,
            response.interval > 0
        else {
            throw .unsupportedResponse
        }

        return GitHubDeviceFlowSession(
            deviceCode: response.deviceCode,
            userCode: response.userCode,
            verificationURI: configuration.verificationURI,
            expiresIn: response.expiresIn,
            interval: response.interval
        )
    }

    @concurrent
    func poll(
        host: GitHubHost,
        clientID: String,
        deviceCode: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowPollOutcome {
        let configuration: GitHubDeviceFlowConfiguration
        do {
            configuration = try GitHubDeviceFlowConfiguration(
                host: host,
                clientID: clientID
            )
        } catch {
            throw Self.configurationFailure(error)
        }

        let request: URLRequest
        do {
            request = try configuration.tokenPollRequest(
                deviceCode: deviceCode
            )
        } catch {
            throw Self.configurationFailure(error)
        }

        let data = try await perform(request)
        let response = try decode(GitHubDeviceFlowTokenResponse.self, from: data)

        if let error = response.error {
            switch error {
            case "authorization_pending":
                return .pending
            case "slow_down":
                return .slowDown(
                    minimumInterval: response.interval ?? 5
                )
            case "access_denied":
                return .denied
            case "expired_token":
                return .expired
            default:
                throw .unsupportedResponse
            }
        }

        guard
            let accessToken = response.accessToken,
            !accessToken.isEmpty
        else {
            throw .unsupportedResponse
        }

        // Without the GitHub App's expiring-token setting only the
        // access token arrives — the session stays eternal, as before.
        let refreshToken = response.refreshToken.flatMap {
            token -> String? in
            let trimmed = token.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return trimmed.isEmpty ? nil : trimmed
        }
        let expiresAt = response.expiresIn.map {
            Date().addingTimeInterval(TimeInterval($0))
        }

        guard
            let credential = try? GitLabCredential.oauth(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: expiresAt
            )
        else {
            throw .unsupportedResponse
        }

        return .token(credential)
    }

    private func perform(
        _ request: URLRequest
    ) async throws(GitHubDeviceFlowError) -> Data {
        guard !Task.isCancelled else {
            throw .cancelled
        }

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await transport.data(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            if error.code == .cancelled {
                throw .cancelled
            }
            throw .connectivity(error.code)
        } catch {
            throw .transport
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw .unsupportedResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 500...599:
                throw .server(statusCode: httpResponse.statusCode)
            default:
                // Device-flow errors arrive as 200 bodies with an
                // `error` field; non-2xx here means something outside
                // the RFC contract.
                throw .unsupportedResponse
            }
        }

        return data
    }

    private func decode<Response: Decodable>(
        _ type: Response.Type,
        from data: Data
    ) throws(GitHubDeviceFlowError) -> Response {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw .unsupportedResponse
        }
    }

    private static func configurationFailure(
        _ error: GitHubDeviceFlowConfigurationError
    ) -> GitHubDeviceFlowError {
        switch error {
        case .missingClientID:
            .missingClientID
        case .invalidURL:
            .invalidURL
        }
    }
}

private nonisolated struct GitHubDeviceCodeResponse: Decodable, Sendable {
    let deviceCode: String
    let userCode: String
    let verificationURI: String?
    let expiresIn: Int
    let interval: Int

    private enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationURI = "verification_uri"
        case expiresIn = "expires_in"
        case interval
    }
}

/// Token-poll response: the success fields carry the token; errors are
/// RFC 8628 `error` strings (`authorization_pending`, `slow_down`, …).
/// `slow_down` includes the (already increased) `interval` on GitHub.
/// The refresh fields arrive only when the GitHub App has expiring
/// user tokens enabled; both stay optional for forward compatibility.
private nonisolated struct GitHubDeviceFlowTokenResponse: Decodable, Sendable {
    let accessToken: String?
    let refreshToken: String?
    let expiresIn: Int?
    let error: String?
    let interval: Int?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case error
        case interval
    }
}
