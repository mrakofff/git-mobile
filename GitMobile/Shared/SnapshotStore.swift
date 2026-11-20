import Foundation

/// Reads and writes one JSON snapshot file per account inside a
/// directory (the App Group container in production, a temp directory
/// in tests). Reads never throw: a missing, empty, corrupt, mismatched,
/// or unknown-version file is simply "no snapshot".
nonisolated struct SnapshotStore: Sendable {
    enum StoreError: Error, Equatable {
        case invalidAccountID
    }

    private static let filePrefix = "snapshot-"
    private static let fileSuffix = ".json"

    private struct Header: Decodable {
        let schemaVersion: Int
    }

    private let directory: URL

    init(directory: URL) {
        self.directory = directory
    }

    /// The store inside the App Group container, or `nil` when the
    /// container is unavailable (missing entitlement or provisioning).
    static func appGroup(
        identifier: String = SharedAppGroup.identifier
    ) -> SnapshotStore? {
        FileManager.default
            .containerURL(
                forSecurityApplicationGroupIdentifier:
                    identifier
            )
            .map {
                SnapshotStore(
                    directory: $0.appending(
                        path: "Snapshots",
                        directoryHint: .isDirectory
                    )
                )
            }
    }

    func save(_ snapshot: SharedSnapshot) throws {
        let url = try fileURL(for: snapshot.accountID)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try data.write(
            to: url,
            options: [
                .atomic,
                .completeFileProtectionUntilFirstUserAuthentication,
            ]
        )
    }

    func load(accountID: String) -> SharedSnapshot? {
        guard
            let url = try? fileURL(for: accountID),
            let data = try? Data(contentsOf: url),
            let header = try? JSONDecoder().decode(
                Header.self,
                from: data
            ),
            header.schemaVersion
                == SharedSnapshot.currentSchemaVersion
        else {
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard
            let snapshot = try? decoder.decode(
                SharedSnapshot.self,
                from: data
            ),
            snapshot.accountID == accountID
        else {
            return nil
        }
        return snapshot
    }

    /// Every readable snapshot, for extensions that offer an account
    /// choice.
    func loadAll() -> [SharedSnapshot] {
        storedAccountIDs().compactMap(load(accountID:))
    }

    func remove(accountID: String) {
        guard let url = try? fileURL(for: accountID) else {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes every snapshot except those of `keeping`. With the
    /// default empty set this is "remove all" (logout).
    func removeAll(keeping: Set<String> = []) {
        for accountID in storedAccountIDs()
        where !keeping.contains(accountID) {
            remove(accountID: accountID)
        }
    }

    private func storedAccountIDs() -> [String] {
        let names =
            (try? FileManager.default.contentsOfDirectory(
                atPath: directory.path
            )) ?? []
        return names.compactMap { name in
            guard
                name.hasPrefix(Self.filePrefix),
                name.hasSuffix(Self.fileSuffix)
            else {
                return nil
            }
            let accountID = String(
                name
                    .dropFirst(Self.filePrefix.count)
                    .dropLast(Self.fileSuffix.count)
            )
            return Self.isValid(accountID) ? accountID : nil
        }
    }

    private func fileURL(
        for accountID: String
    ) throws -> URL {
        guard Self.isValid(accountID) else {
            throw StoreError.invalidAccountID
        }
        return directory.appending(
            path:
                Self.filePrefix + accountID + Self.fileSuffix,
            directoryHint: .notDirectory
        )
    }

    /// Account IDs become file names, so only a safe alphabet is
    /// accepted (no separators, no dots).
    private static func isValid(_ accountID: String) -> Bool {
        !accountID.isEmpty
            && accountID.utf8.count <= 128
            && accountID.utf8.allSatisfy {
                ($0 >= 0x30 && $0 <= 0x39)
                    || ($0 >= 0x41 && $0 <= 0x5A)
                    || ($0 >= 0x61 && $0 <= 0x7A)
                    || $0 == 0x2D
                    || $0 == 0x5F
            }
    }
}
