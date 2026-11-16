import Foundation
import Observation

nonisolated struct CommitDateGroup:
    Equatable,
    Identifiable,
    Sendable
{
    let day: Date
    let commits: [Commit]

    var id: Date {
        day
    }
}

nonisolated enum CommitHistoryGrouper {
    static func group(
        _ commits: [Commit],
        calendar: Calendar = .current
    ) -> [CommitDateGroup] {
        var groups: [CommitDateGroup] = []
        for commit in commits {
            let day = calendar.startOfDay(
                for: commit.authoredDate
            )
            if
                let last = groups.last,
                last.day == day
            {
                groups[groups.count - 1] = CommitDateGroup(
                    day: last.day,
                    commits: last.commits + [commit]
                )
            } else {
                groups.append(
                    CommitDateGroup(
                        day: day,
                        commits: [commit]
                    )
                )
            }
        }
        return groups
    }

    static func dayTitle(
        _ day: Date,
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("dMMMM")
        return formatter.string(from: day)
    }
}

@MainActor
@Observable
final class RepositoryFileHistoryModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([CommitDateGroup])
        case failed(GitLabSessionClientError)
    }

    private(set) var state: State = .idle
    private(set) var isLoadingNextPage = false
    private(set) var nextPageURL: URL?
    private(set) var didFailNextPage = false

    private let projectID: Int
    private let ref: String
    private let path: String?
    private let loader: any CommitLoading

    init(
        projectID: Int,
        ref: String,
        path: String?,
        loader: any CommitLoading
    ) {
        self.projectID = projectID
        self.ref = ref
        self.path = path
        self.loader = loader
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        guard
            case let .failed(error) = state,
            error.requiresReauthentication
        else {
            return nil
        }
        return error
    }

    func loadIfNeeded() async {
        guard state == .idle else {
            return
        }
        await load()
    }

    func retry() async {
        await load()
    }

    func loadNextPageIfNeeded(
        after group: CommitDateGroup
    ) async {
        guard
            case let .loaded(groups) = state,
            groups.last?.id == group.id,
            let nextPageURL,
            !isLoadingNextPage
        else {
            return
        }

        isLoadingNextPage = true
        didFailNextPage = false
        do {
            let page = try await loader.loadCommitsPage(
                projectID: projectID,
                refName: ref,
                path: path,
                all: false,
                after: nextPageURL
            )
            guard !Task.isCancelled else {
                return
            }
            self.nextPageURL = page.nextPageURL
            if case let .loaded(existingGroups) = state {
                state = .loaded(
                    CommitHistoryGrouper.group(
                        existingGroups.flatMap(\.commits)
                            + page.items
                    )
                )
            }
        } catch {
            guard !Task.isCancelled else {
                return
            }
            didFailNextPage = true
        }
        isLoadingNextPage = false
    }

    func retryNextPage() async {
        didFailNextPage = false
        await loadNextPageIfNeeded(
            after: lastGroupOrEmpty
        )
    }

    private var lastGroupOrEmpty: CommitDateGroup {
        guard
            case let .loaded(groups) = state,
            let last = groups.last
        else {
            return CommitDateGroup(
                day: .distantPast,
                commits: []
            )
        }
        return last
    }

    private func load() async {
        state = .loading
        do {
            let page = try await loader.loadCommitsPage(
                projectID: projectID,
                refName: ref,
                path: path,
                all: false,
                after: nil
            )
            guard !Task.isCancelled else {
                return
            }
            nextPageURL = page.nextPageURL
            state = .loaded(
                CommitHistoryGrouper.group(
                    page.items
                )
            )
        } catch {
            guard !Task.isCancelled else {
                return
            }
            state = .failed(error)
        }
    }
}

@MainActor
@Observable
final class RepositoryFileBlameModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([BlameRange])
        case failed(GitLabSessionClientError)
    }

    private(set) var state: State = .idle

    private let projectID: Int
    private let ref: String
    private let path: String
    private let loader: any RepositoryBrowsing

    init(
        projectID: Int,
        ref: String,
        path: String,
        loader: any RepositoryBrowsing
    ) {
        self.projectID = projectID
        self.ref = ref
        self.path = path
        self.loader = loader
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        guard
            case let .failed(error) = state,
            error.requiresReauthentication
        else {
            return nil
        }
        return error
    }

    func loadIfNeeded() async {
        guard state == .idle else {
            return
        }
        await load()
    }

    func retry() async {
        await load()
    }

    private func load() async {
        state = .loading
        do {
            let ranges = try await loader.loadBlame(
                projectID: projectID,
                ref: ref,
                path: path
            )
            guard !Task.isCancelled else {
                return
            }
            state = .loaded(ranges)
        } catch {
            guard !Task.isCancelled else {
                return
            }
            state = .failed(error)
        }
    }
}

@MainActor
@Observable
final class RepositoryLastCommitModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded(Commit, count: Int?)
        case failed(GitLabSessionClientError)
    }

    private(set) var state: State = .idle

    private let projectID: Int
    private let ref: String
    private let loader: any CommitLoading

    init(
        projectID: Int,
        ref: String,
        loader: any CommitLoading
    ) {
        self.projectID = projectID
        self.ref = ref
        self.loader = loader
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        guard
            case let .failed(error) = state,
            error.requiresReauthentication
        else {
            return nil
        }
        return error
    }

    func loadIfNeeded() async {
        guard state == .idle else {
            return
        }
        state = .loading
        do {
            let page = try await loader.loadCommitsPage(
                projectID: projectID,
                refName: ref,
                path: nil,
                all: false,
                after: nil
            )
            guard !Task.isCancelled else {
                return
            }
            if let commit = page.items.first {
                state = .loaded(
                    commit,
                    count: page.nextPageURL == nil
                        ? page.items.count
                        : nil
                )
            } else {
                state = .idle
            }
        } catch {
            guard !Task.isCancelled else {
                return
            }
            state = .failed(error)
        }
    }
}
