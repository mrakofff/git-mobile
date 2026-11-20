import Foundation
import Testing
@testable import GitMobile

@Suite("Shared snapshot writer")
@MainActor
struct SharedSnapshotWriterTests {
    private let store = SnapshotStore(
        directory: URL.temporaryDirectory.appending(
            path: "SharedSnapshotWriterTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
    )

    @Test("Merges partial updates into the stored snapshot")
    func mergesPartialUpdates() throws {
        var clock = Date(timeIntervalSince1970: 1_700_000_000)
        let writer = SharedSnapshotWriter(
            store: store,
            now: { clock }
        )
        let todo = SharedSnapshot.Item(
            id: "todo:1",
            title: "Review",
            project: "group/project",
            state: "Assigned",
            webURL: nil,
            updatedAt: nil
        )

        writer.update(accountID: "alpha") {
            $0.counts.reviewRequests = 3
        }
        clock = clock.addingTimeInterval(60)
        writer.update(accountID: "alpha") {
            $0.counts.todos = 1
            $0.todos = [todo]
        }

        let snapshot = try #require(store.load(accountID: "alpha"))
        #expect(snapshot.counts.reviewRequests == 3)
        #expect(snapshot.counts.todos == 1)
        #expect(snapshot.todos == [todo])
        #expect(snapshot.generatedAt == clock)
    }

    @Test("Removes one account without touching another")
    func removesOneAccount() {
        let writer = SharedSnapshotWriter(store: store)
        writer.update(accountID: "alpha") { $0.counts.todos = 1 }
        writer.update(accountID: "beta") { $0.counts.todos = 2 }

        writer.remove(accountID: "alpha")

        #expect(store.load(accountID: "alpha") == nil)
        #expect(store.load(accountID: "beta")?.counts.todos == 2)
    }

    @Test("Maps GitLab models to newest-first, capped rows")
    func mapsGitLabRows() {
        let mergeRequests = (1...15).map {
            makeTestMergeRequest(
                id: $0,
                iid: $0,
                updatedAt: Date(
                    timeIntervalSince1970: 1_700_000_000 + Double($0)
                ),
                reference: "group/project!\($0)"
            )
        }

        let rows = SharedSnapshot.mergeRequestRows(mergeRequests)

        #expect(rows.count == SharedSnapshot.rowLimit)
        #expect(rows.first?.id == "merge-request:42:15")
        #expect(rows.first?.project == "group/project")
    }
}
