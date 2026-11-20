import Foundation

/// Reads the GitHub.com OAuth Client ID baked into the build — the
/// env-first pattern of `GitLabOAuthRuntimeConfiguration`. Empty in
/// dev builds until the user registers the GitHub App and fills the
/// build setting; the sign-in sheet then offers manual entry, which
/// is also the path GitHub Enterprise users take.
@MainActor
enum GitHubDeviceFlowRuntimeConfiguration {
    static let environmentKey = "GITHUB_COM_OAUTH_CLIENT_ID"
    static let informationPropertyListKey = "GitHubComOAuthClientID"

    static func githubComClientID(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> String? {
        normalizedClientID(environment[environmentKey])
            ?? normalizedClientID(
                informationPropertyList?[informationPropertyListKey] as? String
            )
    }

    private static func normalizedClientID(_ value: String?) -> String? {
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
