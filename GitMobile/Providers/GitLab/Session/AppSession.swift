import Foundation
import Observation

@MainActor
@Observable
final class AppSession {
    nonisolated enum AuthenticationNotice:
        Equatable,
        Sendable,
        CustomStringConvertible
    {
        case expiredOrRevoked

        var description: String {
            switch self {
            case .expiredOrRevoked:
                "Your session expired or was revoked. Sign in again."
            }
        }
    }

    nonisolated enum State:
        Equatable,
        Sendable,
        CustomStringConvertible,
        CustomDebugStringConvertible
    {
        case restoring
        case signedOut
        case signedIn(GitLabStoredSession)
        case failed(GitLabCredentialStoreError)

        var description: String {
            switch self {
            case .restoring:
                "restoring"
            case .signedOut:
                "signedOut"
            case let .signedIn(session):
                "signedIn(host: \(session.host.siteURL.absoluteString), "
                    + "username: \(session.user.username), credential: <redacted>)"
            case let .failed(error):
                "failed(\(error))"
            }
        }

        var debugDescription: String {
            description
        }
    }

    private(set) var state: State = .restoring
    private(set) var authenticationNotice:
        AuthenticationNotice?
    private(set) var accounts:
        [GitLabAccountSummary] = []
    private(set) var committedAccountIDs:
        [GitLabAccountID] = []
    private(set) var inactiveAccountIDs:
        [GitLabAccountID] = []
    private(set) var activeAccountID:
        GitLabAccountID?

    let credentialStore: any GitLabCredentialStore
    let responseCache: any GitLabResponseCaching
    let avatarResponseCache:
        any GitLabResponseCaching
    let jobTraceStore:
        any GitLabJobTraceStoring
    let discussionDraftStore:
        any GitLabDiscussionDraftStoring
    let resourceEditDraftStore:
        any GitLabResourceEditDraftStoring
    let issueCreationDraftStore:
        any GitLabIssueCreationDraftStoring
    let projectStarStateStore:
        GitLabProjectStarStateStore
    let snapshotWriter: SharedSnapshotWriter

    private let accountIndexStore:
        any GitLabAccountIndexStoring
    private let currentDate: () -> Date
    private var transitionSequence = 0

    var storedSession: GitLabStoredSession? {
        guard case let .signedIn(session) = state else {
            return nil
        }

        return session
    }

    var inactiveAccounts:
        [GitLabAccountSummary]
    {
        accounts.filter {
            inactiveAccountIDs.contains($0.id)
        }
    }

    func isInactive(
        accountID: GitLabAccountID
    ) -> Bool {
        inactiveAccountIDs.contains(accountID)
    }

    init(
        credentialStore: any GitLabCredentialStore,
        accountIndexStore:
            any GitLabAccountIndexStoring =
                InMemoryGitLabAccountIndexStore(),
        responseCache: any GitLabResponseCaching =
            InMemoryGitLabResponseCache(),
        avatarResponseCache:
            any GitLabResponseCaching =
                InMemoryGitLabResponseCache(),
        jobTraceStore:
            any GitLabJobTraceStoring =
                InMemoryGitLabJobTraceStore(),
        discussionDraftStore:
            any GitLabDiscussionDraftStoring =
                InMemoryGitLabDiscussionDraftStore(),
        resourceEditDraftStore:
            any GitLabResourceEditDraftStoring =
                InMemoryGitLabResourceEditDraftStore(),
        issueCreationDraftStore:
            any GitLabIssueCreationDraftStoring =
                InMemoryGitLabIssueCreationDraftStore(),
        projectStarStateStore:
            GitLabProjectStarStateStore =
                GitLabProjectStarStateStore(),
        snapshotWriter: SharedSnapshotWriter =
            SharedSnapshotWriter(store: nil),
        currentDate: @escaping () -> Date = Date.init
    ) {
        self.credentialStore = credentialStore
        self.accountIndexStore = accountIndexStore
        self.responseCache = responseCache
        self.avatarResponseCache =
            avatarResponseCache
        self.jobTraceStore = jobTraceStore
        self.discussionDraftStore =
            discussionDraftStore
        self.resourceEditDraftStore =
            resourceEditDraftStore
        self.issueCreationDraftStore =
            issueCreationDraftStore
        self.projectStarStateStore =
            projectStarStateStore
        self.snapshotWriter = snapshotWriter
        self.currentDate = currentDate
    }

    func restore() async {
        let transition = beginTransition()
        state = .restoring
        authenticationNotice = nil
        inactiveAccountIDs = []

        await jobTraceStore.prepare()
        guard isCurrent(transition) else {
            return
        }

        do {
            let persistedIndex = try accountIndexStore.load()
            guard isCurrent(transition) else {
                return
            }

            var index = persistedIndex
            publish(index)

            var sawInactiveSession = false

            // Inspect the persisted active account first and
            // fall back to the remaining accounts in stored
            // order. Loads stay lazy so a credential store is
            // only read for accounts that activation needs.
            let activeAccountID = persistedIndex.activeAccountID
            var candidateAccountIDs:
                [GitLabAccountID] = []
            if
                let activeAccountID,
                index.accounts.contains(
                    where: { $0.id == activeAccountID }
                )
            {
                candidateAccountIDs.append(activeAccountID)
            }
            candidateAccountIDs.append(
                contentsOf: index.accounts.map(\.id).filter {
                    $0 != activeAccountID
                }
            )

            for accountID in candidateAccountIDs {
                let session = try await credentialStore.load(
                    for: accountID
                )
                guard isCurrent(transition) else {
                    return
                }

                if let session, canRestore(session) {
                    if index.activeAccountID != accountID {
                        index = try activating(
                            accountID,
                            in: index
                        )
                        try accountIndexStore.save(index)
                    }
                    publish(index)
                    state = .signedIn(session)
                    return
                }

                if session != nil {
                    // Expired or revoked: keep the account
                    // and its data, only flag it as inactive
                    // for this launch.
                    sawInactiveSession = true
                    markInactive(accountID)
                } else {
                    // Drop the index entry whose credential
                    // is gone and purge its stale data.
                    index = try removing(
                        accountID,
                        from: index
                    )
                    await purgeCaches(for: accountID)
                    guard isCurrent(transition) else {
                        return
                    }
                    try accountIndexStore.save(index)
                    publish(index)
                }
            }

            if sawInactiveSession {
                authenticationNotice = .expiredOrRevoked
            }
            state = .signedOut
        } catch {
            guard isCurrent(transition) else {
                return
            }
            state = .failed(error)
        }
    }

    func establish(
        _ session: GitLabStoredSession
    ) async throws(GitLabCredentialStoreError) {
        let transition = beginTransition()
        let accountID = GitLabAccountID(
            session: session
        )
        let previousSession = try await credentialStore.load(
            for: accountID
        )
        guard isCurrent(transition) else {
            return
        }

        try await credentialStore.save(session)
        guard isCurrent(transition) else {
            await restoreCredential(
                previousSession,
                replacing: session
            )
            return
        }

        let currentIndex = try makeIndex()
        let updatedIndex: GitLabAccountIndex

        do {
            updatedIndex = try currentIndex.upserting(
                GitLabAccountSummary(session: session),
                makeActive: true
            )
            try accountIndexStore.save(updatedIndex)
        } catch {
            await restoreCredential(
                previousSession,
                replacing: session
            )
            throw .corruptData
        }

        guard isCurrent(transition) else {
            return
        }
        publish(updatedIndex)
        authenticationNotice = nil
        clearInactive(accountID)
        state = .signedIn(session)
    }

    func switchAccount(
        to accountID: GitLabAccountID
    ) async throws(GitLabCredentialStoreError) {
        guard
            accounts.contains(where: { $0.id == accountID })
        else {
            throw .corruptData
        }
        guard !inactiveAccountIDs.contains(accountID) else {
            throw .expiredSession
        }

        let transition = beginTransition()
        guard
            let session = try await credentialStore.load(
                for: accountID
            ),
            canRestore(session)
        else {
            throw .expiredSession
        }
        guard isCurrent(transition) else {
            return
        }

        let updatedIndex: GitLabAccountIndex

        do {
            updatedIndex = try makeIndex().activating(
                accountID
            )
            try accountIndexStore.save(updatedIndex)
        } catch {
            throw .corruptData
        }

        publish(updatedIndex)
        authenticationNotice = nil
        state = .signedIn(session)
    }

    func removeAccount(
        _ accountID: GitLabAccountID
    ) async throws(GitLabCredentialStoreError) {
        try await removeAccount(
            accountID,
            removesDrafts: true
        )
    }

    private func removeAccount(
        _ accountID: GitLabAccountID,
        removesDrafts: Bool
    ) async throws(GitLabCredentialStoreError) {
        guard
            accounts.contains(where: { $0.id == accountID })
        else {
            return
        }

        let transition = beginTransition()
        let previousState = state
        let previousIndex = try makeIndex()
        let removedSession: GitLabStoredSession?

        if
            let activeSession = storedSession,
            GitLabAccountID(session: activeSession)
                == accountID
        {
            removedSession = activeSession
        } else {
            removedSession = try await credentialStore.load(
                for: accountID
            )
            guard isCurrent(transition) else {
                return
            }
        }

        let updatedIndex: GitLabAccountIndex

        do {
            updatedIndex = try previousIndex.removing(
                accountID
            )
            try accountIndexStore.save(updatedIndex)
        } catch {
            throw .corruptData
        }

        publish(
            updatedIndex,
            commitsAccountList: false
        )
        if previousIndex.activeAccountID == accountID {
            state = .restoring
        }

        do {
            if let removedSession {
                _ = try await credentialStore.delete(
                    accountID,
                    ifCurrentSessionIs: removedSession
                )
            }
        } catch {
            guard isCurrent(transition) else {
                commitRemoval(of: accountID)
                return
            }
            try? accountIndexStore.save(
                previousIndex
            )
            publish(previousIndex)
            state = previousState
            throw error
        }

        commitRemoval(of: accountID)
        clearInactive(accountID)

        if !accounts.contains(where: { $0.id == accountID }) {
            AccountAccentThemeStore.remove(for: accountID)
            await purgeCaches(
                for: accountID,
                cancelIfAccountReturns: true
            )
            if removesDrafts {
                await discussionDraftStore
                    .removeAll(for: accountID)
                await resourceEditDraftStore
                    .removeAll(for: accountID)
                await issueCreationDraftStore
                    .removeAll(for: accountID)
            }
        }

        guard isCurrent(transition) else {
            return
        }

        guard
            previousIndex.activeAccountID
                == accountID
        else {
            return
        }

        guard
            let nextAccountID =
                updatedIndex.activeAccountID
        else {
            state = .signedOut
            return
        }

        do {
            guard
                let nextSession =
                    try await credentialStore.load(
                        for: nextAccountID
                    ),
                canRestore(nextSession)
            else {
                await restore()
                return
            }
            guard isCurrent(transition) else {
                return
            }

            state = .signedIn(nextSession)
        } catch {
            guard isCurrent(transition) else {
                return
            }
            state = .failed(error)
            throw error
        }
    }

    func signOut() async throws(GitLabCredentialStoreError) {
        guard let activeAccountID else {
            return
        }

        try await removeAccount(
            activeAccountID
        )
        if accounts.isEmpty {
            authenticationNotice = nil
        }
    }

    func invalidateAuthentication(
        _ notice: AuthenticationNotice,
        for accountID: GitLabAccountID
    ) async {
        guard activeAccountID == accountID else {
            return
        }

        authenticationNotice = notice
        markInactive(accountID)

        do {
            try await activateFallbackAccount(
                afterDeactivating: accountID
            )
        } catch {
            state = .failed(error)
        }
    }

    /// Deactivates `accountID` without deleting anything and
    /// falls back to the first restorable remaining account.
    /// Throws only if credential-store reads fail.
    private func activateFallbackAccount(
        afterDeactivating accountID: GitLabAccountID
    ) async throws(GitLabCredentialStoreError) {
        guard
            let fallbackAccountID =
                accounts.first(where: {
                    $0.id != accountID
                        && !inactiveAccountIDs.contains($0.id)
                })?.id
        else {
            state = .signedOut
            return
        }

        let transition = beginTransition()
        guard
            let session = try await credentialStore.load(
                for: fallbackAccountID
            ),
            canRestore(session)
        else {
            // The list already excludes inactive and
            // missing accounts, so treat this as a
            // corruption signal.
            throw .corruptData
        }
        guard isCurrent(transition) else {
            return
        }

        let updatedIndex: GitLabAccountIndex

        do {
            updatedIndex = try makeIndex().activating(
                fallbackAccountID
            )
            try accountIndexStore.save(updatedIndex)
        } catch {
            throw .corruptData
        }

        publish(updatedIndex)
        state = .signedIn(session)
    }

    func handleAuthenticationFailure(
        _ error: GitLabSessionClientError,
        for accountID: GitLabAccountID
    ) async {
        guard error.requiresReauthentication else {
            return
        }

        await invalidateAuthentication(
            .expiredOrRevoked,
            for: accountID
        )
    }

    func dismissAuthenticationNotice() {
        authenticationNotice = nil
    }

    /// Merges `mutate` into the account's shared snapshot. Skipped once
    /// the account is gone so a late load cannot resurrect its data.
    func updateSnapshot(
        for accountID: GitLabAccountID,
        _ mutate: (inout SharedSnapshot) -> Void
    ) {
        guard
            let account = accounts.first(where: {
                $0.id == accountID
            })
        else {
            return
        }
        let label =
            "@\(account.user.username) · "
            + (account.host.siteURL.host(percentEncoded: false)
                ?? account.host.siteURL.absoluteString)
        snapshotWriter.update(
            accountID: accountID.snapshotKey
        ) { snapshot in
            snapshot.accountLabel = label
            mutate(&snapshot)
        }
    }

    func synchronizeRefreshedSession(
        _ refreshedSession: GitLabStoredSession,
        for accountID: GitLabAccountID
    ) {
        guard
            activeAccountID == accountID,
            GitLabAccountID(
                session: refreshedSession
            ) == accountID,
            case let .signedIn(currentSession) = state,
            currentSession.host == refreshedSession.host,
            currentSession.user.id == refreshedSession.user.id,
            currentSession.oauthApplicationID
                == refreshedSession.oauthApplicationID,
            currentSession.credentialKind == .oauth,
            refreshedSession.credentialKind == .oauth
        else {
            return
        }

        state = .signedIn(refreshedSession)
    }

    private func canRestore(
        _ session: GitLabStoredSession
    ) -> Bool {
        guard
            session.credentialKind == .oauth,
            let expiresAt = session.oauthExpiresAt,
            expiresAt <= currentDate()
        else {
            return true
        }

        return session.canRefreshOAuth
    }

    private func markInactive(
        _ accountID: GitLabAccountID
    ) {
        guard !inactiveAccountIDs.contains(accountID) else {
            return
        }

        inactiveAccountIDs.append(accountID)
    }

    private func clearInactive(
        _ accountID: GitLabAccountID
    ) {
        inactiveAccountIDs.removeAll {
            $0 == accountID
        }
    }

    private func makeIndex()
        throws(GitLabCredentialStoreError)
        -> GitLabAccountIndex
    {
        do {
            return try GitLabAccountIndex(
                accounts: accounts,
                activeAccountID: activeAccountID
            )
        } catch {
            throw .corruptData
        }
    }

    private func removing(
        _ accountID: GitLabAccountID,
        from index: GitLabAccountIndex
    ) throws(GitLabCredentialStoreError)
        -> GitLabAccountIndex
    {
        do {
            return try index.removing(accountID)
        } catch {
            throw .corruptData
        }
    }

    private func activating(
        _ accountID: GitLabAccountID,
        in index: GitLabAccountIndex
    ) throws(GitLabCredentialStoreError)
        -> GitLabAccountIndex
    {
        do {
            return try index.activating(accountID)
        } catch {
            throw .corruptData
        }
    }

    private func publish(
        _ index: GitLabAccountIndex,
        commitsAccountList: Bool = true
    ) {
        accounts = index.accounts
        activeAccountID = index.activeAccountID
        if commitsAccountList {
            commitPublishedAccountList()
        }
    }

    private func commitPublishedAccountList() {
        committedAccountIDs = accounts.map(\.id)
    }

    private func commitRemoval(
        of accountID: GitLabAccountID
    ) {
        guard
            !accounts.contains(
                where: { $0.id == accountID }
            )
        else {
            return
        }
        committedAccountIDs.removeAll {
            $0 == accountID
        }
    }

    private func purgeCaches(
        for accountID: GitLabAccountID,
        cancelIfAccountReturns: Bool = false
    ) async {
        await responseCache.removeAll(
            for: GitLabCacheAccount(
                host: accountID.host,
                userID: accountID.userID
            )
        )
        await avatarResponseCache.removeAll(
            for: GitLabCacheAccount(
                host: accountID.host,
                userID: accountID.userID
            )
        )
        projectStarStateStore.removeAll(
            for: accountID
        )
        snapshotWriter.remove(
            accountID: accountID.snapshotKey
        )
        if
            cancelIfAccountReturns,
            accounts.contains(
                where: { $0.id == accountID }
            )
        {
            return
        }
        await jobTraceStore.removeAll(
            for: accountID
        )
    }

    private func restoreCredential(
        _ previousSession: GitLabStoredSession?,
        replacing savedSession: GitLabStoredSession
    ) async {
        if let previousSession {
            _ = try? await credentialStore.replace(
                previousSession,
                ifCurrentSessionIs: savedSession
            )
        } else {
            _ = try? await credentialStore.delete(
                GitLabAccountID(
                    session: savedSession
                ),
                ifCurrentSessionIs: savedSession
            )
        }
    }

    private func beginTransition() -> Int {
        transitionSequence &+= 1
        return transitionSequence
    }

    private func isCurrent(
        _ transition: Int
    ) -> Bool {
        transition == transitionSequence
    }
}
