import Foundation

/// Where the update relay lives, plus whether it is configured at all.
///
/// The URL is injected from the build (`GITMOBILE_RELAY_BASE_URL`
/// xcconfig value surfaced through the Info.plist key
/// `GitMobileRelayBaseURL`), so personal builds and fresh clones
/// without a Secrets file simply run without the relay and everything
/// falls back to local-only updating. Tests can inject their own value.
@MainActor
enum RelayConfiguration {
    static let informationPropertyListKey = "GitMobileRelayBaseURL"
    static let environmentKey = "GITMOBILE_RELAY_BASE_URL"

    static func baseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> URL? {
        for raw in [environment[environmentKey], informationPropertyList?[informationPropertyListKey] as? String] {
            guard
                let raw,
                let value = normalized(raw)
            else {
                continue
            }
            return value
        }
        return nil
    }

    private static func normalized(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            return nil
        }
        guard let scheme = url.scheme?.lowercased() else {
            return nil
        }
        guard scheme == "https" || scheme == "http" else {
            return nil
        }
        // Developer builds may point at a localhost relay; anything
        // else must not quietly downgrade to cleartext.
        if scheme == "http" {
            let host = url.host?.lowercased() ?? ""
            let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]
            guard localHosts.contains(host) || host.hasSuffix(".local") else {
                return nil
            }
        }
        return url
    }
}
