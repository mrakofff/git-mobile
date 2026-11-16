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
}
