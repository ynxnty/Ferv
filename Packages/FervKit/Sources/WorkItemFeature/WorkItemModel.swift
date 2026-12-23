import Domain
import Foundation
import Observation

/// What caused a sync attempt.
public enum WorkItemSyncTrigger: Equatable, Sendable {
    case launch
    case appBecameActive
    case itemOpened
    case periodic
    case manual

    var isAutomatic: Bool { self != .manual }
}

public enum WorkItemDetailTab: Hashable, Sendable {
    case overview
    case session
    case commits
    case files
}

/// Loads and caches issues and pull requests, keeping them fresh while a repository is displayed.
@MainActor
@Observable
public final class WorkItemModel {
    public var language: Language

    /// What the list shows. The kind also drives the board.
    public var filter = WorkItemFilter()
    /// The tab chosen last. It is kept while moving between items.
    public var detailTab = WorkItemDetailTab.overview

    public private(set) var activeRepository: Repository?
    public private(set) var summaries: [WorkItemSummary] = []
    public private(set) var selectedItemID: WorkItemID?
    public private(set) var detail: WorkItemDetail?
    public private(set) var isSyncing = false
    public private(set) var isLoadingDetail = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var syncFailure: WorkItemSyncFailure?
    public private(set) var rateLimitedUntil: Date?

    /// The login of the user, once known.
    public private(set) var viewer: String?
    /// Comments being written, by item. They stay until they were posted.
    public var commentDrafts: [WorkItemID: String] = [:]
    /// Comments for reviews being written, by item.
    public var reviewDrafts: [WorkItemID: String] = [:]
    /// Items with a change that is being sent to GitHub.
    public private(set) var changing: Set<WorkItemID> = []
    /// Why the last change to an item failed.
    public private(set) var changeFailures: [WorkItemID: String] = [:]

    private let github: any GitHub & GitHubEditing & GitHubPullRequests & GitHubClosing
    private let cache: any WorkItemCache
    private let mergeMethods: any MergeMethodStore
    private let now: @Sendable () -> Date
    private let autoSyncInterval: Duration
    private var syncingRepositories: Set<String> = []
    private var loadingDetails: Set<WorkItemID> = []
    /// Items created in Ferv that no list from GitHub has contained so far.
    private var createdItems: [WorkItemID: WorkItemSummary] = [:]
    /// Counts changes made on GitHub, to recognize lists that were fetched before them.
    private var changeCount = 0

    public init(
        github: any GitHub & GitHubEditing & GitHubPullRequests & GitHubClosing,
        cache: any WorkItemCache,
        mergeMethods: any MergeMethodStore,
        language: Language = .en,
        now: @escaping @Sendable () -> Date = { Date() },
        autoSyncInterval: Duration = .seconds(60)
    ) {
        self.github = github
        self.cache = cache
        self.mergeMethods = mergeMethods
        self.language = language
        self.now = now
        self.autoSyncInterval = autoSyncInterval
        self.rateLimitedUntil = cache.loadRateLimitReset()
    }

    public var isOffline: Bool {
        syncFailure == .offline
    }

    public var syncStatusText: String {
        if isSyncing { return translate("Syncing…") }
        guard let lastSyncedAt else { return translate("Never synced") }
        return translate("Last synced {{time}}", ["time": Self.timestampString(lastSyncedAt)])
    }

    /// The items of the active repository that match the current filter.
    public var filteredItems: [WorkItemSummary] { filter.apply(to: summaries) }

    /// Issues have no commits or files, so they fall back to the overview.
    public var visibleDetailTab: WorkItemDetailTab {
        detail?.kind == .issue && (detailTab == .commits || detailTab == .files) ? .overview : detailTab
    }

    public func openCount(_ kind: WorkItemKind) -> Int {
        summaries.count { $0.kind == kind && $0.state.isOpen }
    }

    /// A short time such as "2 hours ago" in the display language.
    public func relativeTime(_ date: Date) -> String {
        RelativeTime.text(for: date, now: now(), language: language)
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    /// Shows the cached content for a repository and resets the current selection.
    public func setActiveRepository(_ repository: Repository?) {
        guard repository != activeRepository else { return }
        activeRepository = repository
        selectedItemID = nil
        detail = nil
        isLoadingDetail = false
        guard let repository else {
            summaries = []
            lastSyncedAt = nil
            syncFailure = nil
            isSyncing = false
            return
        }
        summaries = cache.loadSummaries(for: repository.fullName)
        let state = cache.loadSyncState(for: repository.fullName)
        lastSyncedAt = state.lastSyncedAt
        syncFailure = state.lastFailure
    }

    /// Keeps the displayed repository fresh: syncs once and then every interval until cancelled.
    public func runAutoSync() async {
        guard let repository = activeRepository else { return }
        await sync(repository: repository, trigger: .launch)
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: autoSyncInterval)
            } catch {
                break
            }
            guard !Task.isCancelled, activeRepository?.id == repository.id else { break }
            await sync(repository: repository, trigger: .periodic)
        }
    }

    public func sync(repository: Repository, trigger: WorkItemSyncTrigger = .manual) async {
        let current = now()
        if let until = rateLimitedUntil {
            if current < until {
                if trigger.isAutomatic {
                    if activeRepository?.id == repository.id {
                        syncFailure = .rateLimited(until: until)
                    }
                    return
                }
            } else {
                clearExpiredRateLimit(for: repository)
            }
        }

        let repositoryID = repository.id
        guard !syncingRepositories.contains(repositoryID) else { return }
        syncingRepositories.insert(repositoryID)
        if activeRepository?.id == repositoryID { isSyncing = true }

        defer {
            syncingRepositories.remove(repositoryID)
            if activeRepository?.id == repositoryID { isSyncing = false }
        }

        if viewer == nil, case .connected(let username) = await github.connection() { viewer = username }
        do {
            var items: [WorkItemSummary]
            var count: Int
            repeat {
                count = changeCount
                items = try await github.fetchWorkItems(in: repository.fullName)
                // A list from before a change would bring back the old state.
            } while count != changeCount
            items = includingCreated(items, in: repository)
            cache.saveSummaries(items, for: repository.fullName)
            var state = cache.loadSyncState(for: repository.fullName)
            state.lastSyncedAt = now()
            state.lastFailure = nil
            cache.saveSyncState(state, for: repository.fullName)
            if rateLimitedUntil != nil {
                rateLimitedUntil = nil
                cache.saveRateLimitReset(nil)
            }

            if activeRepository?.id == repositoryID {
                summaries = items
                lastSyncedAt = state.lastSyncedAt
                syncFailure = nil
            }
        } catch {
            commitSyncFailure(Self.failure(from: error), for: repository.fullName)
            return
        }
        // Checks and comments change without the list showing it, so the open item is refreshed as well.
        if trigger == .periodic || trigger == .appBecameActive, let id = selectedItemID, id.belongs(to: repository) {
            await fetchDetail(id)
        }
    }

    /// Opens an item that Ferv has just created on GitHub.
    public func showCreated(_ id: WorkItemID, in repository: Repository) async {
        changeCount += 1
        await reveal(id, in: repository)
        guard let created = cache.loadDetail(id) else { return await sync(repository: repository, trigger: .manual) }
        if activeRepository?.id == repository.id, selectedItemID == id { filter = WorkItemFilter(kind: created.kind) }
        createdItems[id] = created.summary
        if activeRepository?.id == repository.id { summaries = includingCreated(summaries, in: repository) }
        await sync(repository: repository, trigger: .manual)
    }

    /// Adds new items that GitHub's list does not contain yet. It can lag behind for a moment.
    private func includingCreated(_ items: [WorkItemSummary], in repository: Repository) -> [WorkItemSummary] {
        for id in items.map(\.id) { createdItems[id] = nil }
        return createdItems.values.filter { $0.id.belongs(to: repository) } + items
    }

    /// Loads the new state of an item that was changed on GitHub, without navigating to it.
    public func refresh(_ id: WorkItemID) async {
        changeCount += 1
        await refreshDetail(id)
        if let repository = activeRepository, id.belongs(to: repository) { await sync(repository: repository, trigger: .manual) }
    }

    private func clearExpiredRateLimit(for repository: Repository) {
        rateLimitedUntil = nil
        cache.saveRateLimitReset(nil)
        if case .rateLimited = syncFailure { syncFailure = nil }
        var state = cache.loadSyncState(for: repository.fullName)
        if case .rateLimited = state.lastFailure {
            state.lastFailure = nil
            cache.saveSyncState(state, for: repository.fullName)
        }
    }

    private func commitSyncFailure(_ failure: WorkItemSyncFailure, for repository: String) {
        var state = cache.loadSyncState(for: repository)
        state.lastFailure = failure
        cache.saveSyncState(state, for: repository)

        if activeRepository?.id == repository.lowercased() {
            syncFailure = failure
        }
        if case .rateLimited(let until) = failure {
            rateLimitedUntil = until
            cache.saveRateLimitReset(until)
        }
    }

    /// Opens an item using its cache immediately, then refreshes the detail and the repository.
    public func openItem(_ id: WorkItemID) async {
        selectedItemID = id
        detail = cache.loadDetail(id)
        isLoadingDetail = loadingDetails.contains(id)
        await fetchDetail(id)
        if let repository = activeRepository,
           repository.id == id.repository.lowercased() {
            await sync(repository: repository, trigger: .itemOpened)
        }
    }

    /// Opens an item wherever it is, adjusting the list so that the item appears in it.
    public func reveal(_ id: WorkItemID, in repository: Repository) async {
        setActiveRepository(repository)
        await openLinkedItem(WorkItemReference(repository: id.repository, number: id.number))
    }

    /// Follows a link to another item, showing it in the list as well when it belongs to this repository.
    public func openLinkedItem(_ reference: WorkItemReference) async {
        if let item = summaries.first(where: {
            $0.id.number == reference.number && $0.id.repository.lowercased() == reference.repository.lowercased()
        }) {
            filter = WorkItemFilter(kind: item.kind, state: item.state.isOpen ? .open : .closed)
            await openItem(item.id)
        } else {
            await openItem(WorkItemID(repository: reference.repository, number: reference.number))
        }
    }

    private func fetchDetail(_ id: WorkItemID) async {
        if let until = rateLimitedUntil, now() < until { return }
        guard !loadingDetails.contains(id) else { return }
        loadingDetails.insert(id)
        if selectedItemID == id { isLoadingDetail = true }
        defer {
            loadingDetails.remove(id)
            if selectedItemID == id { isLoadingDetail = false }
        }

        do {
            let fetched = try await github.fetchWorkItemDetail(id)
            cache.saveDetail(fetched)
            updateSummary(from: fetched)
            if selectedItemID == id { detail = fetched }
        } catch {
            commitSyncFailure(Self.failure(from: error), for: id.repository)
        }
    }

    /// Asks GitHub for the current state of items in any repository. Items whose state could not be read are left out.
    public func states(of ids: [WorkItemID]) async -> [WorkItemID: WorkItemState] {
        var states: [WorkItemID: WorkItemState] = [:]
        for id in ids {
            if let until = rateLimitedUntil, now() < until { break }
            do {
                states[id] = try await github.state(of: id)
            } catch {
                // Other failures show up in the next sync, and the state is asked for again.
                let failure = Self.failure(from: error)
                if case .rateLimited = failure { commitSyncFailure(failure, for: id.repository) }
            }
        }
        return states
    }

    /// Prepares the command palette for the registered repositories.
    public func palette(for repositories: [Repository]) -> PaletteModel {
        PaletteModel(repositories: repositories, language: language, cache: cache)
    }

    /// Starts writing an issue or pull request, depending on which list is shown.
    public func newItem() -> NewItemModel? {
        activeRepository.map { NewItemModel(kind: filter.kind, repository: $0, language: language, github: github) }
    }

    // MARK: - Changing items

    /// Changes are only possible while GitHub can be reached (ADR 0003).
    public func canChange(_ id: WorkItemID) -> Bool { !isOffline && !changing.contains(id) }

    public func postComment(on id: WorkItemID) async {
        let body = (commentDrafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let posted = await change(id) { try await self.github.addComment(body, to: id) }
        // Text written while the comment was being sent belongs to the next one.
        if posted, commentDrafts[id]?.trimmingCharacters(in: .whitespacesAndNewlines) == body { commentDrafts[id] = nil }
    }

    public func reopen(_ id: WorkItemID) async {
        await change(id) { try await self.github.setOpen(true, id) }
    }

    /// Prepares the confirmation for merging or closing an item.
    public func closing(_ item: WorkItemDetail, by action: ClosingModel.Action, localWork: LocalWork) -> ClosingModel {
        ClosingModel(item: item, action: action, localWork: localWork, language: language, github: github, mergeMethods: mergeMethods)
    }

    /// Why the user cannot review a pull request, or nil if they can.
    public func reviewBlocker(for item: WorkItemDetail) -> String? {
        if isOffline { return translate("Not available offline.") }
        // GitHub logins are not case-sensitive.
        if let viewer, viewer.lowercased() == item.author.lowercased() {
            return translate("You cannot review your own pull request.")
        }
        return nil
    }

    /// Returns whether the review was sent. Requesting changes needs a comment.
    public func submitReview(_ review: WorkItemReview, on item: WorkItemDetail) async -> Bool {
        guard item.kind == .pullRequest, item.state.isOpen, reviewBlocker(for: item) == nil else { return false }
        if case .requestChanges(let comment) = review, comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        // The verdict applies to what was on screen, not to commits that arrived in the meantime.
        return await change(item.id) {
            try await self.github.submitReview(review, commit: item.headSHA, on: item.id)
        }
    }

    public func setTask(_ task: MarkdownTask, done: Bool, in id: WorkItemID) async {
        await change(id) { try await self.github.setTask(task, done: done, in: id) }
    }

    /// Runs a change and shows the item's new state afterwards, even if the change failed.
    @discardableResult
    private func change(_ id: WorkItemID, _ work: @MainActor () async throws -> Void) async -> Bool {
        guard canChange(id) else { return false }
        changing.insert(id)
        defer { changing.remove(id) }
        changeFailures[id] = nil
        var succeeded = true
        do {
            try await work()
            changeCount += 1
        } catch {
            changeFailures[id] = ErrorMessage.text(for: error, language: language)
            succeeded = false
        }
        await refreshDetail(id)
        return succeeded
    }

    private func refreshDetail(_ id: WorkItemID) async {
        // A fetch that started before the change could bring back the old state.
        while loadingDetails.contains(id) { try? await Task.sleep(for: .milliseconds(50)) }
        await fetchDetail(id)
    }

    private func updateSummary(from detail: WorkItemDetail) {
        let repository = detail.id.repository
        var cached = cache.loadSummaries(for: repository)
        guard let index = cached.firstIndex(where: { $0.id == detail.id }) else { return }
        let updated = detail.summary
        if cached[index] != updated {
            cached[index] = updated
            cache.saveSummaries(cached, for: repository)
            if activeRepository?.id == repository.lowercased() {
                summaries = cached
            }
        }
    }

    public var failureReason: String? {
        guard let syncFailure else { return nil }
        switch syncFailure {
        case .offline:
            return translate("Offline. Showing the last synced content.")
        case .rateLimited(let until):
            return translate(
                "GitHub rate limit reached. Automatic sync resumes at {{time}}.",
                ["time": Self.timeString(until)]
            )
        case .notInstalled:
            return translate("GitHub CLI is not installed.")
        case .unauthorized:
            return translate("GitHub authentication failed. Run `gh auth login`.")
        case .notFound:
            return translate("Repository was not found on GitHub.")
        case .failed(let message):
            return message
        }
    }

    private static func failure(from error: Error) -> WorkItemSyncFailure {
        guard let apiError = error as? GitHubAPIError else {
            return .failed(error.localizedDescription)
        }
        switch apiError {
        case .rateLimited(let until):
            return .rateLimited(until: until)
        case .offline:
            return .offline
        case .notInstalled:
            return .notInstalled
        case .unauthorized:
            return .unauthorized
        case .notFound:
            return .notFound
        case .server(let message):
            return .failed(message)
        case .taskNotFound:
            return .failed(ErrorMessage.text(for: apiError, language: .en))
        }
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    private static func timestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
