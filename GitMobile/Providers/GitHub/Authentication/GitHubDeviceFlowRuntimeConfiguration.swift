import Foundation

/// Reads the GitHub.com OAuth Client ID baked into the build — the
/// env-first pattern of `GitLabOAuthRuntimeConfiguration`. Empty in
/// dev builds until the user registers the GitHub App and fills the
/// build setting; the sign-in sheet then offers manual entry, which
/// is also the path GitHub Enterprise users take.
@MainActor
enum GitHubDeviceFlowRuntimeConfiguration {
    nonisolated static let environmentKey = "GITHUB_COM_OAUTH_CLIENT_ID"
    nonisolated static let informationPropertyListKey = "GitHubComOAuthClientID"
    nonisolated static let secretEnvironmentKey =
        "GITHUB_COM_OAUTH_CLIENT_SECRET"
    nonisolated static let secretInformationPropertyListKey =
        "GitHubComOAuthClientSecret"

    nonisolated static func githubComClientID(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> String? {
        normalizedClientID(environment[environmentKey])
            ?? normalizedClientID(
                informationPropertyList?[informationPropertyListKey] as? String
            )
    }

    /// Empty in builds without a local Secrets.xcconfig: the web flow
    /// needs it for the token exchange and the sign-in falls back to
    /// the Device Flow, which does not.
    nonisolated static func githubComClientSecret(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> String? {
        normalizedClientID(environment[secretEnvironmentKey])
            ?? normalizedClientID(
                informationPropertyList?[secretInformationPropertyListKey]
                    as? String
            )
    }

    /// The complete web-flow configuration, present only when both the
    /// Client ID and the client secret are baked into the build — the
    /// sign-in gate between the web flow and the Device Flow.
    static func githubComWebFlowConfiguration(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> GitHubOAuthConfiguration? {
        guard
            let clientID = githubComClientID(
                environment: environment,
                informationPropertyList: informationPropertyList
            ),
            let clientSecret = githubComClientSecret(
                environment: environment,
                informationPropertyList: informationPropertyList
            )
        else {
            return nil
        }

        return try? GitHubOAuthConfiguration(
            clientID: clientID,
            clientSecret: clientSecret
        )
    }

    nonisolated private static func normalizedClientID(_ value: String?) -> String? {
        let normalizedValue = value?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        // An unfilled build setting resolves to the literal placeholder
        // or an empty string — neither is a usable client ID.
        guard
            let normalizedValue,
            !normalizedValue.isEmpty,
            !normalizedValue.contains("$(")
        else {
            return nil
        }
        return normalizedValue
    }
}
