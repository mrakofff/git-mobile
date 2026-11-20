import Foundation
import Testing
@testable import GitMobile

@Suite("Snapshot store")
struct SnapshotStoreTests {
    private let directory: URL
    private let store: SnapshotStore

    init() {
        directory = URL.temporaryDirectory.appending(
            path: "SnapshotStoreTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        store = SnapshotStore(directory: directory)
    }

    @Test("Round-trips a snapshot")
    func roundTrip() throws {
        let snapshot = Self.makeSnapshot(
            accountID: "alpha",
            rows: 3
        )

        try store.save(snapshot)

        #expect(store.load(accountID: "alpha") == snapshot)
    }

    @Test("Ignores unknown or older schema versions")
    func ignoresOtherSchemaVersions() throws {
        for version in [0, SharedSnapshot.currentSchemaVersion + 1] {
            try write(
                #"{"schemaVersion":\#(version),"accountID":"alpha"}"#,
                accountID: "alpha"
            )

            #expect(store.load(accountID: "alpha") == nil)
        }
    }

    @Test("Treats empty, corrupt, and mismatched files as no snapshot")
    func ignoresUnreadableFiles() throws {
        try write("", accountID: "alpha")
        #expect(store.load(accountID: "alpha") == nil)

        try write("{not json", accountID: "alpha")
        #expect(store.load(accountID: "alpha") == nil)

        try write(#"{"schemaVersion":1}"#, accountID: "alpha")
        #expect(store.load(accountID: "alpha") == nil)

        try store.save(Self.makeSnapshot(accountID: "beta", rows: 1))
        store.remove(accountID: "alpha")
        try FileManager.default.moveItem(
            at: fileURL("beta"),
            to: fileURL("alpha")
        )
        #expect(store.load(accountID: "alpha") == nil)
    }

    @Test("Keeps accounts isolated")
    func isolatesAccounts() throws {
        let alpha = Self.makeSnapshot(accountID: "alpha", rows: 2)
        let beta = Self.makeSnapshot(accountID: "beta", rows: 4)
        try store.save(alpha)
        try store.save(beta)

        #expect(store.load(accountID: "alpha") == alpha)
        #expect(store.load(accountID: "beta") == beta)
        #expect(Set(store.loadAll().map(\.accountID)) == ["alpha", "beta"])

        store.remove(accountID: "alpha")
        #expect(store.load(accountID: "alpha") == nil)
        #expect(store.load(accountID: "beta") == beta)

        try store.save(alpha)
        store.removeAll(keeping: ["beta"])
        #expect(store.load(accountID: "alpha") == nil)
        #expect(store.load(accountID: "beta") == beta)

        store.removeAll()
        #expect(store.loadAll().isEmpty)
    }

    @Test("Rejects account IDs that could escape the directory")
    func rejectsUnsafeAccountIDs() {
        for accountID in ["", "../escape", "a/b", ".hidden", "a.b"] {
            #expect(throws: SnapshotStore.StoreError.invalidAccountID) {
                try store.save(
                    Self.makeSnapshot(accountID: accountID, rows: 1)
                )
            }
            #expect(store.load(accountID: accountID) == nil)
        }
    }

    @Test("Stays within the size budget for 20 rows per list")
    func staysWithinSizeBudget() throws {
        try store.save(Self.makeSnapshot(accountID: "alpha", rows: 20))

        let size = try #require(
            FileManager.default.attributesOfItem(
                atPath: fileURL("alpha").path
            )[.size] as? Int
        )
        #expect(size <= 50_000)
    }

    @Test("Pro flag round-trips through the shared defaults")
    func proFlagRoundTrips() throws {
        let suite = "SnapshotStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sink = AppGroupProEntitlementStore(defaults: defaults)

        #expect(!sink.isProActive)
        sink.setProActive(true)
        #expect(sink.isProActive)
        sink.setProActive(false)
        #expect(!sink.isProActive)
    }

    private func fileURL(_ accountID: String) -> URL {
        directory.appending(path: "snapshot-\(accountID).json")
    }

    private func write(
        _ contents: String,
        accountID: String
    ) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: fileURL(accountID))
    }

    /// Realistic row sizes: long titles, deep project paths, full URLs.
    static func makeSnapshot(
        accountID: String,
        rows: Int
    ) -> SharedSnapshot {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let items = (0..<rows).map { index in
            SharedSnapshot.Item(
                id: "merge-request:4242:\(index)",
                title: "Refactor the authentication token refresh "
                    + "path to avoid a double submit (\(index))",
                project: "group/subgroup/another-subgroup/project",
                state: "Opened",
                webURL: URL(
                    string:
                        "https://gitlab.example.com/group/subgroup/"
                        + "another-subgroup/project/-/merge_requests/\(index)"
                ),
                updatedAt: date
            )
        }
        let pipelines = (0..<rows).map { index in
            SharedSnapshot.Pipeline(
                id: "pipeline:\(index)",
                project: "group/subgroup/another-subgroup/project",
                ref: "feature/some-long-branch-name-\(index)",
                status: "failed",
                webURL: URL(
                    string:
                        "https://gitlab.example.com/group/subgroup/"
                        + "another-subgroup/project/-/pipelines/\(index)"
                ),
                updatedAt: date
            )
        }
        return SharedSnapshot(
            accountID: accountID,
            generatedAt: date,
            counts: .init(
                reviewRequests: rows,
                assignedMergeRequests: rows,
                todos: rows,
                failedPipelines: rows
            ),
            reviewRequests: items,
            assignedMergeRequests: items,
            issues: items,
            todos: items,
            pipelines: pipelines
        )
    }
}
