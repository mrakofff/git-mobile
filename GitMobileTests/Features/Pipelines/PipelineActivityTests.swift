import Foundation
import Testing
@testable import GitMobile

@Suite("Pipeline Live Activity state mapping")
struct PipelineActivityStateMapperTests {
    @Test("Raw CI statuses map to active or finished activity states")
    func statusMapping() {
        let expectations: [(String, PipelineActivityStatus)] = [
            ("created", .waiting),
            ("pending", .waiting),
            ("preparing", .waiting),
            ("waiting_for_resource", .waiting),
            ("scheduled", .waiting),
            ("running", .running),
            ("canceling", .canceling),
            ("success", .passed),
            ("failed", .failed),
            ("canceled", .canceled),
            ("skipped", .skipped),
            ("manual", .manual),
            ("something_new", .unknown),
        ]
        for (raw, expected) in expectations {
            #expect(
                PipelineActivityStateMapper.status(
                    for: GitLabCIStatus(rawValue: raw)
                ) == expected
            )
        }
        let active = expectations.filter { $0.1.isActive }.map(\.1)
        #expect(
            Set(active) == [.waiting, .running, .canceling]
        )
    }

    @Test("The activity stops exactly when the app's own polling stops")
    func activeMatchesPolling() {
        for raw in [
            "created", "waiting_for_resource", "preparing", "pending",
            "running", "canceling", "scheduled", "success", "failed",
            "canceled", "skipped", "manual", "waiting_for_callback",
        ] {
            let status = GitLabCIStatus(rawValue: raw)
            let mapped = PipelineActivityStateMapper.status(for: status)
            #expect(
                mapped.isActive == status.isActivelyChanging,
                "\(raw)"
            )
        }
    }

    @Test("Running pipeline reports current stage and counts live job slots")
    func runningProgress() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "running",
            startedAt: "2026-11-20T10:00:00Z"
        )
        let stages = try await PipelineActivityFixtures.stages([
            (900, "unit", "test", "running"),
            (850, "lint", "test", "success"),
            (800, "unit", "test", "failed"),  // superseded attempt
            (700, "build", "build", "success"),
            (950, "deploy", "deploy", "created"),
            (960, "approve", "deploy", "manual"),  // optional gate
        ])

        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )

        #expect(state.status == .running)
        #expect(state.stage == "test")
        #expect(state.totalJobs == 4)
        #expect(state.completedJobs == 2)
        #expect(state.progress == 0.5)
        #expect(state.startedAt != nil)
        #expect(state.duration == nil)
    }

    @Test("Failed pipeline names the failed stage and freezes the duration")
    func failedState() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "failed",
            duration: 312
        )
        let stages = try await PipelineActivityFixtures.stages([
            (700, "build", "build", "success"),
            (800, "unit", "test", "failed"),
            (900, "deploy", "deploy", "skipped"),
        ])

        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )

        #expect(state.status == .failed)
        #expect(state.stage == "test")
        #expect(state.startedAt == nil)
        #expect(state.duration == 312)
    }

    @Test("Stages get an aggregate status and counters, hidden past the cap")
    func stageSummaries() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "running"
        )
        let stages = try await PipelineActivityFixtures.stages([
            (100, "build", "build", "success"),
            (200, "unit", "test", "running"),
            (201, "lint", "test", "success"),
            (300, "approve", "review", "manual"),
            (400, "publish", "a-very-long-stage-name", "created"),
        ])

        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )

        #expect(
            state.stages.map(\.status)
                == [.passed, .running, .manual, .pending]
        )
        #expect(state.stages[1].done == 1)
        #expect(state.stages[1].total == 2)
        #expect(state.stages[3].name == "a-very-lo…")
        #expect(state.stagesDone == 1)
        #expect(state.stagesTotal == 4)
        #expect(state.hiddenStages == 0)
    }

    @Test("A failed job fails its stage; skipped stages count as done")
    func failedStageSummary() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "failed",
            duration: 10
        )
        let stages = try await PipelineActivityFixtures.stages([
            (100, "build", "build", "success"),
            (200, "unit", "test", "failed"),
            (201, "lint", "test", "success"),
            (300, "ship", "deploy", "skipped"),
        ])

        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )

        #expect(state.stages.map(\.status) == [.passed, .failed, .skipped])
        #expect(state.stagesDone == 2)
    }

    @Test("Worst-case content state stays far below the 4 KB limit")
    func payloadSize() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "running",
            startedAt: "2026-11-20T10:00:00Z"
        )
        let stages = try await PipelineActivityFixtures.stages(
            (1...20).map {
                (
                    $0 * 10,
                    "job-with-a-long-name-\($0)",
                    "stage-with-a-very-long-name-\($0)",
                    "running"
                )
            }
        )

        var state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )
        state.stage = String(repeating: "x", count: 200)
        let encoded = try JSONEncoder().encode(state)

        #expect(
            state.stages.count
                == PipelineActivityAttributes.ContentState.maxStages
        )
        #expect(state.hiddenStages == 12)
        #expect(state.stagesTotal == 20)
        #expect(encoded.count < 2_048, "\(encoded.count) bytes")
    }

    @Test("A stage link rides on the web URL and survives the content link")
    func stageDeepLink() throws {
        let web = try #require(
            URL(
                string:
                    "https://gitlab.com/acme/api/-/pipelines/501"
            )
        )

        let link = SharedDeepLink.content(web, stageIndex: 2)

        // Parses like any content link, with the stage on its fragment.
        let components = try #require(
            URLComponents(url: link, resolvingAgainstBaseURL: false)
        )
        let inner = try #require(
            components.queryItems?.first { $0.name == "url" }?.value
        ).flatMap { URL(string: $0) }
        #expect(components.queryItems?.count == 1)
        #expect(SharedDeepLink.stageIndex(in: try #require(inner)) == 2)
        #expect(SharedDeepLink.stageIndex(in: web) == nil)

        let host = try GitLabHost("gitlab.com")
        let result = GitLabDeepLinkParser.parse(
            try #require(inner),
            for: host
        )
        #expect(
            result
                == .supported(
                    .pipeline(
                        pathWithNamespace: "acme/api",
                        pipelineID: 501,
                        focusStageIndex: 2
                    )
                )
        )
    }

    @Test("A passed pipeline is always fully complete")
    func passedIsComplete() async throws {
        let pipeline = try PipelineActivityFixtures.pipeline(
            status: "success",
            duration: 90
        )
        let stages = try await PipelineActivityFixtures.stages([
            (700, "build", "build", "success"),
            (800, "unit", "test", "success"),
        ])

        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages
        )

        #expect(state.status == .passed)
        #expect(state.stage == nil)
        #expect(state.progress == 1)
    }

    @Test("Attributes derive the project path from the web URL")
    func attributes() throws {
        let attributes = PipelineActivityStateMapper.attributes(
            for: try PipelineActivityFixtures.pipeline(status: "running")
        )

        #expect(attributes.projectPath == "acme/platform/payments")
        #expect(attributes.pipelineNumber == 12)
        #expect(attributes.ref == "main")
        #expect(
            attributes.deepLink
                == SharedDeepLink.content(
                    URL(
                        string:
                            "https://gitlab.com/acme/platform/payments/-/pipelines/501"
                    )!
                )
        )
    }
}

@MainActor
@Suite("Pipeline Live Activity tracker")
struct PipelineActivityTrackerTests {
    @Test("Without Pro nothing is started")
    func proGate() async throws {
        let host = FakeActivityHost()
        let tracker = PipelineActivityTracker(host: host)
        let key = try PipelineActivityFixtures.key(501)

        let result = await tracker.start(
            key,
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: [],
            isProActive: false
        ) { FakeSource() }

        #expect(result == .requiresPro)
        #expect(host.live.isEmpty)
        #expect(!tracker.isTracking(key))
    }

    @Test("Turned-off Live Activities are reported, not requested")
    func disabled() async throws {
        let host = FakeActivityHost()
        host.areActivitiesEnabled = false
        let tracker = PipelineActivityTracker(host: host)

        let result = await tracker.start(
            try PipelineActivityFixtures.key(501),
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: [],
            isProActive: true
        ) { FakeSource() }

        #expect(result == .disabled)
        #expect(host.live.isEmpty)
    }

    @Test("A new tracking replaces the oldest once the cap is reached")
    func concurrencyCap() async throws {
        let host = FakeActivityHost()
        let tracker = PipelineActivityTracker(host: host)

        for id in 1...(PipelineActivityTracker.maxConcurrent + 1) {
            let result = await tracker.start(
                try PipelineActivityFixtures.key(id),
                pipeline: try PipelineActivityFixtures.pipeline(
                    id: id,
                    status: "running"
                ),
                stages: [],
                isProActive: true
            ) { FakeSource() }
            #expect(result == .started)
        }

        #expect(
            host.live.count == PipelineActivityTracker.maxConcurrent
        )
        #expect(
            !tracker.isTracking(try PipelineActivityFixtures.key(1))
        )
        #expect(
            tracker.isTracking(
                try PipelineActivityFixtures.key(
                    PipelineActivityTracker.maxConcurrent + 1
                )
            )
        )
    }

    @Test("A terminal status ends the activity and Retry restarts it")
    func finishAndRetry() async throws {
        let host = FakeActivityHost()
        let tracker = PipelineActivityTracker(host: host)
        let key = try PipelineActivityFixtures.key(501)
        let failed = try PipelineActivityFixtures.pipeline(
            status: "failed",
            duration: 42
        )
        _ = await tracker.start(
            key,
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: [],
            isProActive: true
        ) { FakeSource(results: [.snapshot(failed, [])]) }
        let firstID = try #require(host.requests.first?.id)

        // The screen reports the terminal status; the tracker finishes
        // from its own consistent fetch, not from the screen's stages.
        await tracker.pipelineDidChange(
            key,
            pipeline: failed,
            stages: []
        )

        #expect(!tracker.isTracking(key))
        let ended = try #require(host.ended[firstID])
        #expect(ended.finalState?.status == .failed)
        #expect(
            ended.dismissal
                == .after(PipelineActivityTracker.finishedLinger)
        )

        // Retry: same pipeline is running again.
        await tracker.pipelineDidChange(
            key,
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: []
        )

        #expect(tracker.isTracking(key))
        #expect(host.requests.count == 2)
        #expect(host.ended[firstID]?.dismissal == .immediate)
        #expect(host.live.count == 1)
    }

    @Test("Polling ends the activity when the pipeline finishes")
    func pollingFinishes() async throws {
        let host = FakeActivityHost()
        let tracker = PipelineActivityTracker(
            host: host,
            pollInterval: .milliseconds(10)
        )
        let key = try PipelineActivityFixtures.key(501)
        let passed = try PipelineActivityFixtures.pipeline(
            status: "success",
            duration: 5
        )
        _ = await tracker.start(
            key,
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: [],
            isProActive: true
        ) { FakeSource(results: [.snapshot(passed, [])]) }

        for _ in 0..<200 where tracker.isTracking(key) {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(!tracker.isTracking(key))
        #expect(host.live.isEmpty)
    }

    @Test("A signed-out session drops the activity")
    func authenticationFailure() async throws {
        let host = FakeActivityHost()
        let tracker = PipelineActivityTracker(
            host: host,
            pollInterval: .milliseconds(10)
        )
        let key = try PipelineActivityFixtures.key(501)
        _ = await tracker.start(
            key,
            pipeline: try PipelineActivityFixtures.pipeline(
                status: "running"
            ),
            stages: [],
            isProActive: true
        ) { FakeSource(results: [.authenticationFailed]) }

        for _ in 0..<200 where tracker.isTracking(key) {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(!tracker.isTracking(key))
        #expect(host.live.isEmpty)
    }
}

@MainActor
@Suite("Pipeline subscriptions")
struct PipelineSubscriptionTests {
    private func makeTracker(
        host: FakeActivityHost,
        store: FakeSubscriptionStore = FakeSubscriptionStore(),
        isPro: Bool = true,
        isForeground: Bool = true
    ) -> PipelineActivityTracker {
        let tracker = PipelineActivityTracker(
            host: host,
            store: store,
            pollInterval: .seconds(3600),
            subscriptionInterval: .seconds(3600),
            isForeground: { isForeground }
        )
        tracker.isProActive = { isPro }
        return tracker
    }

    private func subscription(
        ref: String? = "main"
    ) throws -> PipelineSubscription {
        PipelineSubscription(
            accountID: try PipelineActivityFixtures.key(1).accountID,
            projectID: 7,
            projectPath: "acme/platform/payments",
            ref: ref
        )
    }

    @Test("Without Pro a subscription is refused and nothing is stored")
    func proGate() async throws {
        let store = FakeSubscriptionStore()
        let tracker = makeTracker(
            host: FakeActivityHost(),
            store: store,
            isPro: false
        )

        let result = await tracker.subscribe(
            try subscription(),
            isProActive: false
        )

        #expect(result == .requiresPro)
        #expect(tracker.subscriptions.isEmpty)
        #expect(store.saved.isEmpty)
    }

    @Test("Subscriptions persist across launches")
    func persistence() async throws {
        let store = FakeSubscriptionStore()
        let tracker = makeTracker(host: FakeActivityHost(), store: store)
        _ = await tracker.subscribe(
            try subscription(),
            isProActive: true
        )

        let relaunched = makeTracker(
            host: FakeActivityHost(),
            store: store
        )

        #expect(relaunched.subscriptions == [try subscription()])
    }

    @Test("A newer running pipeline replaces the subscription's activity")
    func onePerSubscription() async throws {
        let host = FakeActivityHost()
        let tracker = makeTracker(host: host)
        let finder = FakeFinder()
        let accountID = try PipelineActivityFixtures.key(1).accountID
        tracker.register(
            accountID: accountID,
            makeSource: { _ in FakeSource() },
            finder: finder
        )
        _ = await tracker.subscribe(
            try subscription(),
            isProActive: true
        )

        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 501,
            status: "running"
        )
        await tracker.sweepSubscriptions()
        let first = try #require(host.requests.last?.id)
        #expect(tracker.isTracking(try PipelineActivityFixtures.key(501)))

        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 502,
            status: "running"
        )
        await tracker.sweepSubscriptions()

        #expect(host.requests.count == 2)
        #expect(!tracker.isTracking(try PipelineActivityFixtures.key(501)))
        #expect(tracker.isTracking(try PipelineActivityFixtures.key(502)))
        #expect(host.ended[first]?.dismissal == .immediate)
        #expect(host.live.count == 1)
    }

    @Test("A finished or foreign-ref pipeline starts nothing")
    func ignoresFinishedAndOtherRefs() async throws {
        let host = FakeActivityHost()
        let tracker = makeTracker(host: host)
        let finder = FakeFinder()
        tracker.register(
            accountID: try PipelineActivityFixtures.key(1).accountID,
            makeSource: { _ in FakeSource() },
            finder: finder
        )
        _ = await tracker.subscribe(
            try subscription(ref: "release"),
            isProActive: true
        )

        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 501,
            status: "success",
            duration: 3
        )
        await tracker.sweepSubscriptions()
        // `main` is running but the subscription follows `release`.
        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 502,
            status: "running"
        )
        await tracker.sweepSubscriptions()

        #expect(host.requests.isEmpty)
    }

    @Test("In the background nothing is requested")
    func needsForeground() async throws {
        let host = FakeActivityHost()
        let tracker = makeTracker(host: host, isForeground: false)
        let finder = FakeFinder()
        tracker.register(
            accountID: try PipelineActivityFixtures.key(1).accountID,
            makeSource: { _ in FakeSource() },
            finder: finder
        )
        _ = await tracker.subscribe(
            try subscription(ref: nil),
            isProActive: true
        )
        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 501,
            status: "running"
        )

        await tracker.sweepSubscriptions()

        #expect(host.requests.isEmpty)
    }

    @Test("Unsubscribing ends the activity it started")
    func unsubscribeEnds() async throws {
        let host = FakeActivityHost()
        let tracker = makeTracker(host: host)
        let finder = FakeFinder()
        tracker.register(
            accountID: try PipelineActivityFixtures.key(1).accountID,
            makeSource: { _ in FakeSource() },
            finder: finder
        )
        let subscription = try subscription(ref: nil)
        finder.latest = try PipelineActivityFixtures.pipeline(
            id: 501,
            status: "running"
        )
        _ = await tracker.subscribe(subscription, isProActive: true)
        #expect(tracker.isTracking(try PipelineActivityFixtures.key(501)))

        await tracker.unsubscribe(subscription)

        #expect(tracker.subscriptions.isEmpty)
        #expect(!tracker.isTracking(try PipelineActivityFixtures.key(501)))
        #expect(host.live.isEmpty)
    }
}

// MARK: - Fixtures and fakes

@MainActor
private final class FakeSubscriptionStore: PipelineSubscriptionStoring {
    private(set) var saved: [PipelineSubscription] = []

    func load() -> [PipelineSubscription] { saved }
    func save(_ subscriptions: [PipelineSubscription]) {
        saved = subscriptions
    }
}

private final class FakeFinder: GitLabProjectPipelineFinding,
    @unchecked Sendable
{
    var latest: GitLabPipeline?

    func latestPipeline(
        projectID: Int,
        ref: String?
    ) async throws(ProviderError) -> GitLabPipeline? {
        latest
    }
}

@MainActor
final class FakeActivityHost: PipelineActivityHosting {
    struct Request {
        let id: String
        let attributes: PipelineActivityAttributes
    }

    struct Ended {
        let finalState: PipelineActivityAttributes.ContentState?
        let dismissal: PipelineActivityDismissal
    }

    var areActivitiesEnabled = true
    private(set) var requests: [Request] = []
    private(set) var ended: [String: Ended] = [:]
    /// Adopted running activities, served by `adoptRunning`.
    var running: [PipelineActivityHandle] = []
    var pushToStartTokenStream = AsyncStream<Data> { $0.finish() }

    /// Requested and not yet ended with an immediate dismissal.
    var live: [String] {
        requests.map(\.id).filter {
            guard let ended = ended[$0] else {
                return true
            }
            return ended.dismissal != .immediate
                && ended.finalState == nil
        }
    }

    func request(
        attributes: PipelineActivityAttributes,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?,
        wantsPushToken: Bool
    ) throws -> PipelineActivityHandle? {
        let id = "activity-\(requests.count + 1)"
        requests.append(Request(id: id, attributes: attributes))
        // The tracker keys `end`/`update` on the handle's id; a nil
        // handle would make it end an empty id instead of this one.
        return PipelineActivityHandle(
            id: id,
            attributes: attributes,
            pushTokens: AsyncStream { $0.finish() }
        )
    }

    func update(
        id: String,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?
    ) async {}

    func end(
        id: String,
        state: PipelineActivityAttributes.ContentState?,
        dismissal: PipelineActivityDismissal
    ) async {
        ended[id] = Ended(finalState: state, dismissal: dismissal)
    }

    func endAll() async {}

    var pushToStartTokens: AsyncStream<Data> {
        pushToStartTokenStream
    }

    func adoptRunning() async -> [PipelineActivityHandle] {
        running
    }
}

@MainActor
final class FakeSource: PipelineActivitySource {
    private var results: [PipelineActivityFetchResult]

    init(results: [PipelineActivityFetchResult] = []) {
        self.results = results
    }

    func fetch() async -> PipelineActivityFetchResult {
        results.isEmpty ? .failed : results.removeFirst()
    }
}

enum PipelineActivityFixtures {
    static func key(
        _ pipelineID: Int
    ) throws -> PipelineActivityTracker.Key {
        PipelineActivityTracker.Key(
            accountID: GitLabAccountID(
                host: try GitLabHost("gitlab.com"),
                userID: 1
            ),
            route: GitLabPipelineRoute(
                projectID: 7,
                pipelineID: pipelineID
            )!
        )
    }

    static func pipeline(
        id: Int = 501,
        status: String,
        startedAt: String? = nil,
        duration: Int? = nil
    ) throws -> GitLabPipeline {
        let started = startedAt.map {
            #""started_at": "\#($0)","#
        } ?? ""
        let durationField = duration.map {
            #""duration": \#($0),"#
        } ?? ""
        let json = """
            {
              "id": \(id),
              "iid": 12,
              "project_id": 7,
              "sha": "abc123",
              "ref": "main",
              \(started)
              \(durationField)
              "web_url": "https://gitlab.com/acme/platform/payments/-/pipelines/\(id)",
              "status": "\(status)"
            }
            """
        return try decoder().decode(
            GitLabPipeline.self,
            from: Data(json.utf8)
        )
    }

    static func stages(
        _ jobs: [(Int, String, String, String)]
    ) async throws -> [GitLabPipelineStage] {
        let decoded = try jobs.map { id, name, stage, status in
            try decoder().decode(
                GitLabPipelineJob.self,
                from: Data(
                    """
                    {"id": \(id), "name": "\(name)",
                     "stage": "\(stage)", "status": "\(status)"}
                    """.utf8
                )
            )
        }
        return await GitLabPipelineStageProjector.project(
            jobs: decoded,
            triggerJobs: []
        )
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
