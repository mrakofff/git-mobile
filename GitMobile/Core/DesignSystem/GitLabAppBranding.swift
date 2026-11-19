import Foundation

/// App-wide branding constants. Shown on the sign-in screen, footers,
/// and in user-visible error text; kept in one place so rebranding
/// touches a single file.
nonisolated enum GitLabAppBranding {
    static let appName = "Git Mobile"
    static let repositoryOwner = "Mrakoff"
    static let repositoryURL = URL(
        string: "https://github.com/mrakofff/git-mobile"
    )!
    static let privacyPolicyURL = URL(
        string: "https://github.com/mrakofff/git-mobile/"
            + "blob/main/PRIVACY.md"
    )!
    /// Custom EULA entered in App Store Connect once the app sells a
    /// subscription; until then it points at the standard Apple EULA
    /// route via the repo (3.1.2 requires a Terms link on paywalls).
    static let termsOfUseURL = URL(
        string: "https://www.apple.com/legal/internet-services"
            + "/itunes/dev/stdeula/"
    )!
}
