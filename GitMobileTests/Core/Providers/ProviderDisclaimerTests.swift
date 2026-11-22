import Testing
@testable import GitMobile

@Suite("Provider disclaimer")
struct ProviderDisclaimerTests {
    @Test("Global notice covers every known provider")
    func globalNoticeCoversAllProviders() {
        let notice = ProviderDisclaimer.globalNotice()

        #expect(notice.contains("Unofficial client."))
        #expect(notice.contains("GitLab Inc."))
        #expect(notice.contains("GitHub, Inc."))
        #expect(
            notice.contains(
                "trademarks of their respective owners"
            )
        )
        #expect(!notice.contains("Inc.."))
    }

    @Test("Single-provider notice names one holder")
    func singleProviderNotice() {
        let notice = ProviderDisclaimer.notice(
            for: [GitLabProvider.manifest]
        )

        #expect(notice.contains("GitLab Inc."))
        #expect(!notice.contains("GitHub"))
    }

    @Test("Unknown provider ID falls back to neutral wording")
    func unknownProviderIDIsNeutral() {
        let notice = ProviderDisclaimer.notice(
            forProviderID: "not-a-provider"
        )

        #expect(notice.contains("their respective owners"))
        #expect(!notice.contains("GitLab Inc."))
    }

    @Test("Known provider lookup resolves by ID")
    func manifestLookup() {
        #expect(
            KnownProviders.manifest(forID: "gitlab")
                == GitLabProvider.manifest
        )
        #expect(
            KnownProviders.manifest(forID: "github")
                == GitHubProvider.manifest
        )
        #expect(
            KnownProviders.manifest(forID: "missing") == nil
        )
    }

    @Test("GitHub manifest serves the read-only, issues and Actions horizons")
    func githubHorizons() {
        // G5 served the Inbox, Home issue/PR feeds and search.
        #expect(GitHubProvider.manifest.supports(.todos))
        #expect(GitHubProvider.manifest.supports(.search))
        #expect(GitHubProvider.manifest.supports(.homeIssues))
        #expect(GitHubProvider.manifest.supports(.homeMergeRequests))
        #expect(
            HomeModule.myIssues.isSupported(
                by: GitHubProvider.manifest
            )
        )
        #expect(GitHubProvider.manifest.supports(.issues))
        // Issue writes are a later GitHub phase (G6).
        #expect(!GitHubProvider.manifest.supports(.issueWrite))
        #expect(
            GitHubProvider.manifest.issueAPIAccess(.readWrite)
                == .readOnly
        )
        #expect(
            GitLabProvider.manifest.issueAPIAccess(.readWrite)
                == .readWrite
        )
        #expect(
            GitLabProvider.manifest.issueAPIAccess(.readOnly)
                == .readOnly
        )
        // Pull requests are readable; their writes and GitLab-style
        // approvals are not (G4 / G6).
        #expect(GitHubProvider.manifest.supports(.mergeRequests))
        #expect(!GitHubProvider.manifest.supports(.mergeRequestWrite))
        #expect(GitHubProvider.manifest.supports(.pipelines))
        #expect(GitHubProvider.manifest.supports(.pipelineActions))
        #expect(GitHubProvider.manifest.supports(.pipelineTracking))
        #expect(GitHubProvider.manifest.supports(.homePipelines))
        #expect(GitHubProvider.manifest.supports(.repository))
        #expect(GitHubProvider.manifest.supports(.commits))
    }

    @Test("GitLab manifest serves every horizon")
    func gitlabHorizons() {
        for horizon in ProviderHorizon.allCases {
            #expect(GitLabProvider.manifest.supports(horizon))
        }
    }
}
