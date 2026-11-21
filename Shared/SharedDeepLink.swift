import Foundation

/// Links that extensions (widgets, controls) open in the app.
///
/// - Content links reuse the app's existing `git-mobile://open?url=`
///   form, so the regular deep-link pipeline (account matching,
///   browser fallback) handles them.
/// - App actions are fixed destinations that need no account matching.
nonisolated enum SharedDeepLink {
    static let scheme = "git-mobile"

    /// `git-mobile://open?url=<web URL>` for a GitLab web URL.
    static func content(_ webURL: URL) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "open"
        components.queryItems = [
            URLQueryItem(
                name: "url",
                value: webURL.absoluteString
            )
        ]
        return components.url ?? SharedAppAction.inbox.url
    }

    /// Pipeline link that also asks the app to expand one stage: the
    /// stage rides on the web URL's fragment (`#stage=<index>`), which
    /// the regular web-URL parsing ignores.
    static func content(_ webURL: URL, stageIndex: Int) -> URL {
        var components = URLComponents(
            url: webURL,
            resolvingAgainstBaseURL: false
        )
        components?.fragment = "\(stageFragmentKey)=\(stageIndex)"
        return content(components?.url ?? webURL)
    }

    static let stageFragmentKey = "stage"

    /// The stage index asked for by `content(_:stageIndex:)`, if any.
    static func stageIndex(in webURL: URL) -> Int? {
        guard
            let fragment = URLComponents(
                url: webURL,
                resolvingAgainstBaseURL: false
            )?.fragment,
            fragment.hasPrefix("\(stageFragmentKey)="),
            let index = Int(
                fragment.dropFirst(stageFragmentKey.count + 1)
            ),
            index >= 0
        else {
            return nil
        }
        return index
    }
}

/// A fixed destination inside the app that an extension can open.
nonisolated enum SharedAppAction: String, Equatable, Sendable {
    case inbox
    case reviewQueue = "review"
    case mergeRequests = "merge-requests"
    case paywall = "pro"

    var url: URL {
        var components = URLComponents()
        components.scheme = SharedDeepLink.scheme
        components.host = rawValue
        return components.url!
    }

    /// `nil` for any URL that is not an app action (including
    /// `open?url=` content links).
    init?(url: URL) {
        guard
            let components = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            ),
            components.scheme?.lowercased()
                == SharedDeepLink.scheme,
            components.percentEncodedPath.isEmpty,
            components.queryItems?.isEmpty ?? true,
            let host = components.host?.lowercased(),
            let action = Self(rawValue: host)
        else {
            return nil
        }
        self = action
    }
}
