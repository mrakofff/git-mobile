import Foundation
import Testing
@testable import GitMobile

@Suite("Widget state")
struct WidgetStateTests {
    @Test("Without Pro the widget shows the placeholder, even with data")
    func proGate() {
        let snapshot = snapshot("alpha", at: 10)

        #expect(
            WidgetState.resolve(
                isProActive: false,
                snapshots: [snapshot],
                preferredAccountID: "alpha"
            ) == .proRequired
        )
    }

    @Test("Pro without readable snapshots shows the empty placeholder")
    func noSnapshot() {
        #expect(
            WidgetState.resolve(
                isProActive: true,
                snapshots: [],
                preferredAccountID: nil
            ) == .noSnapshot
        )
    }

    @Test("Prefers the chosen account, else the freshest snapshot")
    func accountChoice() {
        let old = snapshot("alpha", at: 10)
        let fresh = snapshot("beta", at: 20)

        #expect(
            WidgetState.resolve(
                isProActive: true,
                snapshots: [old, fresh],
                preferredAccountID: "alpha"
            ) == .content(old)
        )
        for preferred in [nil, "removed-account"] {
            #expect(
                WidgetState.resolve(
                    isProActive: true,
                    snapshots: [old, fresh],
                    preferredAccountID: preferred
                ) == .content(fresh)
            )
        }
    }

    private func snapshot(
        _ accountID: String,
        at seconds: TimeInterval
    ) -> SharedSnapshot {
        var snapshot = SnapshotStoreTests.makeSnapshot(
            accountID: accountID,
            rows: 1
        )
        snapshot.generatedAt = Date(timeIntervalSince1970: seconds)
        return snapshot
    }
}

@Suite("Shared deep links")
struct SharedDeepLinkTests {
    @Test("Every app action round-trips through its URL")
    func actionRoundTrip() {
        for action in [
            SharedAppAction.inbox, .reviewQueue, .mergeRequests, .paywall,
        ] {
            #expect(SharedAppAction(url: action.url) == action)
        }
    }

    @Test("Content links are not app actions and keep the web URL")
    func contentLink() throws {
        let web = try #require(
            URL(
                string:
                    "https://gitlab.example.com/g/p/-/merge_requests/7?a=b&c=d"
            )
        )
        let link = SharedDeepLink.content(web)

        #expect(SharedAppAction(url: link) == nil)
        let components = try #require(
            URLComponents(url: link, resolvingAgainstBaseURL: false)
        )
        #expect(components.host == "open")
        #expect(
            components.queryItems?.first { $0.name == "url" }?.value
                == web.absoluteString
        )
    }

    @Test("Rejects foreign schemes and unknown hosts")
    func rejectsForeignLinks() throws {
        for string in [
            "https://inbox",
            "other-app://inbox",
            "git-mobile://unknown",
            "git-mobile://inbox/extra",
        ] {
            let url = try #require(URL(string: string))
            #expect(SharedAppAction(url: url) == nil)
        }
    }
}
