import Domain
import Foundation
import Testing
import WorkItemFeature

private final class InMemoryWorkItemCache: WorkItemCache {
    var summaries: [String: [WorkItemSummary]] = [:]
    var details: [WorkItemID: WorkItemDetail] = [:]
    var syncStates: [String: WorkItemSyncState] = [:]
    var rateLimitReset: Date?

    func loadSummaries(for repository: String) -> [WorkItemSummary] {
        summaries[repository.lowercased()] ?? []
    }

    func saveSummaries(_ summaries: [WorkItemSummary], for repository: String) {
        self.summaries[repository.lowercased()] = summaries
    }

    func loadDetail(_ id: WorkItemID) -> WorkItemDetail? {
        details[id]
    }

    func saveDetail(_ detail: WorkItemDetail) {
        details[detail.id] = detail
    }

    func loadSyncState(for repository: String) -> WorkItemSyncState {
        syncStates[repository.lowercased()] ?? WorkItemSyncState()
    }

    func saveSyncState(_ state: WorkItemSyncState, for repository: String) {
        syncStates[repository.lowercased()] = state
    }

    func loadRateLimitReset() -> Date? {
        rateLimitReset
    }

    func saveRateLimitReset(_ date: Date?) {
        rateLimitReset = date
    }
}

private final class InMemoryMergeMethods: MergeMethodStore {
    var methods: [String: MergeMethod] = [:]
    func method(for repository: String) -> MergeMethod? { methods[repository] }
    func save(_ method: MergeMethod, for repository: String) { methods[repository] = method }
}

private extension WorkItemModel {
    convenience init(
        github: FakeGitHub, cache: any WorkItemCache, language: Language = .en,
        now: @escaping @Sendable () -> Date = { Date() }, autoSyncInterval: Duration = .seconds(60)
    ) {
        self.init(
            github: github, cache: cache, mergeMethods: InMemoryMergeMethods(), language: language, now: now,
            autoSyncInterval: autoSyncInterval
        )
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func set(_ date: Date) {
        lock.lock()
        current = date
        lock.unlock()
    }

    func callAsFunction() -> Date { now }
}

private actor FakeGitHub: GitHub, GitHubEditing, GitHubPullRequests, GitHubClosing {
    var itemsResult: Result<[WorkItemSummary], GitHubAPIError>
    var detailResult: Result<WorkItemDetail, GitHubAPIError>
    private(set) var itemCalls: [String] = []
    private(set) var detailCalls: [WorkItemID] = []
    private var blockNextFetch = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var countWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    init(
        itemsResult: Result<[WorkItemSummary], GitHubAPIError> = .success([]),
        detailResult: Result<WorkItemDetail, GitHubAPIError> = .failure(.notFound)
    ) {
        self.itemsResult = itemsResult
        self.detailResult = detailResult
    }

    func setItemsResult(_ result: Result<[WorkItemSummary], GitHubAPIError>) {
        itemsResult = result
    }

    func setDetailResult(_ result: Result<WorkItemDetail, GitHubAPIError>) {
        detailResult = result
    }

    func blockNextFetchCall() {
        blockNextFetch = true
    }

    func waitUntilFetchStarted() async {
        if !itemCalls.isEmpty { return }
        await withCheckedContinuation { continuation in
            startWaiters.append(continuation)
        }
    }

    func waitForFetchCount(_ count: Int) async {
        if itemCalls.count >= count { return }
        await withCheckedContinuation { continuation in
            countWaiters.append((count, continuation))
        }
    }

    func releaseBlockedFetch() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }

    func locateExecutable() async -> String? { "/opt/homebrew/bin/gh" }
    func connection() async -> GitHubConnectionState { .connected(username: "octocat") }
    func token() async -> GitHubToken? { nil }
    func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup { .notFound }
    func openItemCount(_ fullName: String) async -> Int? { nil }

    var changeFailure: GitHubAPIError?
    private(set) var changes: [String] = []

    func setChangeFailure(_ failure: GitHubAPIError?) { changeFailure = failure }

    func addComment(_ body: String, to id: WorkItemID) async throws { try record("comment #\(id.number) \(body)") }
    func setTask(_ task: MarkdownTask, done: Bool, in id: WorkItemID) async throws { try record("task \(task.text) \(done)") }

    func submitReview(_ review: WorkItemReview, commit: String?, on id: WorkItemID) async throws {
        try record("\(review) \(commit ?? "")")
    }

    func createIssue(title: String, body: String, in repository: String) async throws -> Int {
        try record("issue \(title) | \(body)")
        return 20
    }

    func branches(in repository: String) async throws -> RepositoryBranches {
        RepositoryBranches(defaultBranch: "main", names: ["fix", "main"])
    }

    func openPullRequest(from branch: String, in repository: String) async throws -> Int? { nil }

    func createPullRequest(_ pullRequest: NewPullRequest, in repository: String) async throws -> Int {
        try record("pull \(pullRequest.title) | \(pullRequest.source) > \(pullRequest.target)")
        return 21
    }

    var options = MergeOptions(methods: [.merge, .squash])

    func set(options: MergeOptions) { self.options = options }
    func mergeOptions(for id: WorkItemID) async throws -> MergeOptions { options }
    func merge(_ id: WorkItemID, method: MergeMethod, commit: String?) async throws { try record("\(method) \(commit ?? "")") }
    func setOpen(_ isOpen: Bool, _ id: WorkItemID) async throws { try record(isOpen ? "reopen" : "close") }

    var states: [WorkItemID: Result<WorkItemState, GitHubAPIError>] = [:]
    private(set) var stateCalls: [WorkItemID] = []

    func set(states: [WorkItemID: Result<WorkItemState, GitHubAPIError>]) { self.states = states }
    func state(of id: WorkItemID) async throws -> WorkItemState {
        stateCalls.append(id)
        return try (states[id] ?? .failure(.notFound)).get()
    }

    private func record(_ change: String) throws {
        if let changeFailure { throw changeFailure }
        changes.append(change)
    }

    func fetchWorkItems(in repository: String) async throws -> [WorkItemSummary] {
        itemCalls.append(repository)
        let startWaiters = startWaiters
        self.startWaiters.removeAll()
        for waiter in startWaiters { waiter.resume() }
        resumeCountWaiters()
        if blockNextFetch {
            blockNextFetch = false
            await withCheckedContinuation { continuation in
                releaseContinuation = continuation
            }
        }
        return try itemsResult.get()
    }

    func fetchWorkItemDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        detailCalls.append(id)
        return try detailResult.get()
    }

    private func resumeCountWaiters() {
        let ready = countWaiters.filter { itemCalls.count >= $0.0 }
        countWaiters.removeAll { itemCalls.count >= $0.0 }
        for waiter in ready { waiter.1.resume() }
    }
}

private func makeSummary(number: Int, repository: String = "acme/web", title: String = "Item") -> WorkItemSummary {
    WorkItemSummary(
        id: WorkItemID(repository: repository, number: number),
        kind: .issue,
        title: title,
        state: .open,
        author: "alice",
        updatedAt: Date(timeIntervalSince1970: 100)
    )
}

private func makeDetail(number: Int, repository: String = "acme/web", title: String = "Item") -> WorkItemDetail {
    WorkItemDetail(
        id: WorkItemID(repository: repository, number: number),
        kind: .issue,
        title: title,
        state: .open,
        author: "alice",
        createdAt: Date(timeIntervalSince1970: 100),
        updatedAt: Date(timeIntervalSince1970: 200)
    )
}

@MainActor
@Test func syncLoadsCachedContentThenUpdatesFromGitHub() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let cached = makeSummary(number: 1, title: "Cached")
    cache.saveSummaries([cached], for: repository.fullName)
    cache.saveSyncState(WorkItemSyncState(lastSyncedAt: Date(timeIntervalSince1970: 100)), for: repository.fullName)
    let fresh = makeSummary(number: 1, title: "Fresh")
    let fake = FakeGitHub(itemsResult: .success([fresh]))
    let clock = TestClock(Date(timeIntervalSince1970: 500))
    let model = WorkItemModel(github: fake, cache: cache, now: clock.callAsFunction)

    model.setActiveRepository(repository)
    #expect(model.summaries == [cached])
    #expect(model.lastSyncedAt == Date(timeIntervalSince1970: 100))

    await model.sync(repository: repository, trigger: .manual)

    #expect(model.summaries == [fresh])
    #expect(model.lastSyncedAt == Date(timeIntervalSince1970: 500))
    #expect(model.syncFailure == nil)
    #expect(cache.loadSummaries(for: "acme/web") == [fresh])
    #expect(cache.loadSyncState(for: "acme/web").lastSyncedAt == Date(timeIntervalSince1970: 500))
    #expect(await fake.itemCalls == ["acme/web"])
}

@MainActor
@Test func syncFailureKeepsCachedContentAndReportsOffline() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let cached = makeSummary(number: 1, title: "Cached")
    cache.saveSummaries([cached], for: repository.fullName)
    cache.saveSyncState(WorkItemSyncState(lastSyncedAt: Date(timeIntervalSince1970: 100)), for: repository.fullName)
    let fake = FakeGitHub(itemsResult: .failure(.offline))
    let clock = TestClock(Date(timeIntervalSince1970: 500))
    let model = WorkItemModel(github: fake, cache: cache, now: clock.callAsFunction)
    model.setActiveRepository(repository)

    await model.sync(repository: repository, trigger: .manual)

    #expect(model.summaries == [cached])
    #expect(model.lastSyncedAt == Date(timeIntervalSince1970: 100))
    #expect(model.syncFailure == .offline)
    #expect(model.isOffline)
    #expect(model.failureReason == "Offline. Showing the last synced content.")
    #expect(cache.loadSummaries(for: "acme/web") == [cached])
    #expect(cache.loadSyncState(for: "acme/web").lastFailure == .offline)
}

@MainActor
@Test func rateLimitStopsAutomaticSyncUntilReset() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let reset = Date(timeIntervalSince1970: 1_000)
    let fake = FakeGitHub(itemsResult: .failure(.rateLimited(until: reset)))
    let clock = TestClock(Date(timeIntervalSince1970: 500))
    let model = WorkItemModel(github: fake, cache: cache, now: clock.callAsFunction)
    model.setActiveRepository(repository)

    await model.sync(repository: repository, trigger: .manual)

    #expect(model.syncFailure == .rateLimited(until: reset))
    #expect(model.rateLimitedUntil == reset)
    #expect(cache.loadRateLimitReset() == reset)
    #expect(await fake.itemCalls.count == 1)

    clock.set(Date(timeIntervalSince1970: 600))
    await model.sync(repository: repository, trigger: .periodic)
    #expect(await fake.itemCalls.count == 1)
    #expect(model.syncFailure == .rateLimited(until: reset))

    clock.set(Date(timeIntervalSince1970: 1_001))
    await fake.setItemsResult(.success([makeSummary(number: 2)]))
    await model.sync(repository: repository, trigger: .periodic)

    #expect(await fake.itemCalls.count == 2)
    #expect(model.syncFailure == nil)
    #expect(model.rateLimitedUntil == nil)
    #expect(cache.loadRateLimitReset() == nil)
    #expect(model.summaries.map(\.id.number) == [2])
}

@MainActor
@Test func concurrentSyncForTheSameRepositoryRunsOnlyOnce() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let fake = FakeGitHub(itemsResult: .success([makeSummary(number: 1)]))
    await fake.blockNextFetchCall()
    let model = WorkItemModel(github: fake, cache: cache)
    model.setActiveRepository(repository)

    let first = Task { @MainActor in
        await model.sync(repository: repository, trigger: .periodic)
    }
    await fake.waitUntilFetchStarted()
    await model.sync(repository: repository, trigger: .periodic)
    await fake.releaseBlockedFetch()
    await first.value

    #expect(await fake.itemCalls.count == 1)
}

@MainActor
@Test func openingAnItemShowsCachedDetailThenRefreshesIt() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let id = WorkItemID(repository: "acme/web", number: 4)
    let cache = InMemoryWorkItemCache()
    let cachedDetail = makeDetail(number: 4, title: "Cached detail")
    cache.saveDetail(cachedDetail)
    cache.saveSummaries([cachedDetail.summary], for: repository.fullName)
    let freshDetail = makeDetail(number: 4, title: "Fresh detail")
    let fake = FakeGitHub(itemsResult: .success([freshDetail.summary]), detailResult: .success(freshDetail))
    let model = WorkItemModel(github: fake, cache: cache)
    model.setActiveRepository(repository)

    await model.openItem(id)

    #expect(model.selectedItemID == id)
    #expect(model.detail == freshDetail)
    #expect(cache.loadDetail(id) == freshDetail)
    #expect(model.summaries.first?.title == "Fresh detail")
    #expect(await fake.detailCalls == [id])
    #expect(await fake.itemCalls == ["acme/web"])
}

@MainActor
@Test func itemDetailStaysVisibleWhenRefreshFails() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let id = WorkItemID(repository: "acme/web", number: 4)
    let cache = InMemoryWorkItemCache()
    let cachedDetail = makeDetail(number: 4, title: "Cached detail")
    cache.saveDetail(cachedDetail)
    cache.saveSummaries([cachedDetail.summary], for: repository.fullName)
    let fake = FakeGitHub(itemsResult: .failure(.offline), detailResult: .failure(.offline))
    let model = WorkItemModel(github: fake, cache: cache)
    model.setActiveRepository(repository)

    await model.openItem(id)

    #expect(model.detail == cachedDetail)
    #expect(model.syncFailure == .offline)
    #expect(model.isOffline)
}

@MainActor
@Test func periodicSyncRepeatsWhileTheRepositoryIsDisplayed() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let fake = FakeGitHub(itemsResult: .success([makeSummary(number: 1)]))
    let model = WorkItemModel(github: fake, cache: cache, autoSyncInterval: .milliseconds(20))
    model.setActiveRepository(repository)

    let task = Task { @MainActor in
        await model.runAutoSync()
    }
    await fake.waitForFetchCount(2)
    task.cancel()
    await task.value

    #expect(await fake.itemCalls.count >= 2)
}

@MainActor
@Test func failureReasonFollowsTheDisplayLanguage() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let fake = FakeGitHub(itemsResult: .failure(.offline))
    let model = WorkItemModel(github: fake, cache: cache, language: .ja)
    model.setActiveRepository(repository)

    await model.sync(repository: repository, trigger: .manual)

    #expect(model.failureReason == "オフラインです。最後に同期した内容を表示しています。")
}

@MainActor
@Test func manualRefreshStillRunsDuringRateLimit() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let cache = InMemoryWorkItemCache()
    let reset = Date(timeIntervalSince1970: 1_000)
    let fake = FakeGitHub(itemsResult: .failure(.rateLimited(until: reset)))
    let clock = TestClock(Date(timeIntervalSince1970: 500))
    let model = WorkItemModel(github: fake, cache: cache, now: clock.callAsFunction)
    model.setActiveRepository(repository)

    await model.sync(repository: repository, trigger: .periodic)
    #expect(await fake.itemCalls.count == 1)
    await model.sync(repository: repository, trigger: .periodic)
    #expect(await fake.itemCalls.count == 1)

    await fake.setItemsResult(.success([makeSummary(number: 3)]))
    await model.sync(repository: repository, trigger: .manual)

    #expect(await fake.itemCalls.count == 2)
    #expect(model.syncFailure == nil)
    #expect(model.rateLimitedUntil == nil)
    #expect(model.summaries.map(\.id.number) == [3])
}

@MainActor
@Test func expiredRateLimitFailureIsClearedFromCache() async {
    let repository = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let reset = Date(timeIntervalSince1970: 1_000)
    let cache = InMemoryWorkItemCache()
    cache.saveRateLimitReset(reset)
    cache.saveSyncState(WorkItemSyncState(lastFailure: .rateLimited(until: reset)), for: repository.fullName)
    let fake = FakeGitHub(itemsResult: .success([makeSummary(number: 1)]))
    await fake.blockNextFetchCall()
    let clock = TestClock(Date(timeIntervalSince1970: 1_001))
    let model = WorkItemModel(github: fake, cache: cache, now: clock.callAsFunction)
    model.setActiveRepository(repository)

    let first = Task { @MainActor in
        await model.sync(repository: repository, trigger: .periodic)
    }
    await fake.waitUntilFetchStarted()
    await model.sync(repository: repository, trigger: .periodic)
    #expect(cache.loadSyncState(for: repository.fullName).lastFailure == nil)
    #expect(cache.loadRateLimitReset() == nil)
    await fake.releaseBlockedFetch()
    await first.value
}

@MainActor
@Test func sameNumberInAnotherRepositoryIsNeverMixedIn() async {
    let cache = InMemoryWorkItemCache()
    cache.saveSummaries([makeSummary(number: 4, repository: "acme/web", title: "Web")], for: "acme/web")
    cache.saveSummaries([makeSummary(number: 4, repository: "acme/api", title: "API")], for: "acme/api")
    let model = WorkItemModel(github: FakeGitHub(itemsResult: .failure(.offline)), cache: cache)

    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    await model.openItem(WorkItemID(repository: "acme/web", number: 4))
    model.setActiveRepository(Repository(fullName: "acme/api", localPath: "/tmp/api"))

    #expect(model.filteredItems.map(\.title) == ["API"])
    #expect(model.selectedItemID == nil)
}

@MainActor
@Test func openCountsAndTimesFollowTheDisplayedRepository() {
    let cache = InMemoryWorkItemCache()
    cache.saveSummaries([makeSummary(number: 1), makeSummary(number: 2)], for: "acme/web")
    let model = WorkItemModel(
        github: FakeGitHub(), cache: cache, language: .ja, now: { Date(timeIntervalSince1970: 7_300) }
    )
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))

    #expect(model.openCount(.issue) == 2)
    #expect(model.openCount(.pullRequest) == 0)
    #expect(model.relativeTime(Date(timeIntervalSince1970: 100)) == "2 時間前")
}

@MainActor
@Test func issuesFallBackToTheOverviewTab() async {
    let model = WorkItemModel(
        github: FakeGitHub(detailResult: .success(makeDetail(number: 1))), cache: InMemoryWorkItemCache()
    )
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    model.detailTab = .files
    await model.openItem(WorkItemID(repository: "acme/web", number: 1))

    #expect(model.visibleDetailTab == .overview)
}

@MainActor
@Test func followingALinkRevealsTheItemInTheList() async {
    let cache = InMemoryWorkItemCache()
    let pull = WorkItemSummary(
        id: WorkItemID(repository: "acme/web", number: 9), kind: .pullRequest, title: "Fix", state: .merged,
        author: "bob", updatedAt: Date(timeIntervalSince1970: 0)
    )
    cache.saveSummaries([makeSummary(number: 1), pull], for: "acme/web")
    let model = WorkItemModel(github: FakeGitHub(itemsResult: .failure(.offline)), cache: cache)
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))

    await model.openLinkedItem(WorkItemReference(repository: "Acme/Web", number: 9))

    #expect(model.selectedItemID == pull.id)
    #expect(model.filteredItems == [pull])
}

@MainActor
@Test func revealingAnItemSwitchesTheRepository() async {
    let cache = InMemoryWorkItemCache()
    cache.saveSummaries([makeSummary(number: 4, repository: "acme/api", title: "API")], for: "acme/api")
    let api = Repository(fullName: "acme/api", localPath: "/tmp/api")
    let model = WorkItemModel(github: FakeGitHub(itemsResult: .failure(.offline)), cache: cache)
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    model.filter = WorkItemFilter(kind: .pullRequest)

    await model.reveal(WorkItemID(repository: "acme/api", number: 4), in: api)
    // The view reports the new selection afterwards. That must not clear it.
    model.setActiveRepository(api)

    #expect(model.activeRepository == api)
    #expect(model.filteredItems.map(\.title) == ["API"])
    #expect(model.selectedItemID == WorkItemID(repository: "acme/api", number: 4))
}

@MainActor
@Test func aNewItemAppearsEvenIfGitHubsListLagsBehind() async {
    let created = makeDetail(number: 9, title: "New")
    let fake = FakeGitHub(itemsResult: .success([makeSummary(number: 1)]), detailResult: .success(created))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
    model.setActiveRepository(web)
    await fake.blockNextFetchCall()
    let running = Task { await model.sync(repository: web, trigger: .periodic) }
    await fake.waitUntilFetchStarted()

    let shown = Task { await model.showCreated(created.id, in: web) }
    await fake.releaseBlockedFetch()
    await running.value
    await shown.value

    #expect(await fake.itemCalls.count >= 2)
    #expect(model.filteredItems.map(\.id.number) == [9, 1])
    #expect(model.detail == created)
}

@MainActor
@Test func aCommentStaysInTheEditorUntilItIsPosted() async {
    let id = WorkItemID(repository: "acme/web", number: 4)
    let fake = FakeGitHub(detailResult: .success(makeDetail(number: 4)))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    await model.openItem(id)
    model.commentDrafts[id] = "  Looks good\n"

    await fake.setChangeFailure(.server("Conversation is locked"))
    await model.postComment(on: id)
    #expect(model.commentDrafts[id] == "  Looks good\n")
    #expect(model.changeFailures[id] == "Conversation is locked")

    await fake.setChangeFailure(nil)
    let fetches = await fake.detailCalls.count
    await model.postComment(on: id)
    #expect(await fake.changes == ["comment #4 Looks good"])
    #expect(model.commentDrafts[id] == nil)
    #expect(model.changeFailures[id] == nil)
    #expect(await fake.detailCalls.count == fetches + 1)

    model.commentDrafts[id] = " \n"
    await model.postComment(on: id)
    #expect(await fake.changes.count == 1)
}

@MainActor
@Test func nothingCanBeChangedOffline() async {
    let id = WorkItemID(repository: "acme/web", number: 4)
    let fake = FakeGitHub(itemsResult: .failure(.offline), detailResult: .failure(.offline))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    await model.openItem(id)

    #expect(!model.canChange(id))
    await model.setTask(MarkdownTask(line: 0, text: "a"), done: true, in: id)
    #expect(await fake.changes.isEmpty)
}

@MainActor
@Test func reviewsAreOnlySentWhenGitHubWouldAcceptThem() async {
    let pull = { (author: String) in
        WorkItemDetail(
            id: WorkItemID(repository: "acme/web", number: 7), kind: .pullRequest, title: "Fix", state: .open, author: author,
            createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0),
            headSHA: "abc"
        )
    }
    let fake = FakeGitHub(detailResult: .success(pull("bob")))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
    model.setActiveRepository(web)
    await model.sync(repository: web)

    // The fake user is `octocat`.
    #expect(model.reviewBlocker(for: pull("Octocat")) == "You cannot review your own pull request.")
    #expect(await !model.submitReview(.approve(comment: ""), on: pull("octocat")))
    #expect(await !model.submitReview(.requestChanges(comment: " \n"), on: pull("bob")))
    #expect(await fake.changes.isEmpty)

    #expect(await model.submitReview(.approve(comment: ""), on: pull("bob")))
    #expect(await model.submitReview(.requestChanges(comment: "Add a test"), on: pull("bob")))
    #expect(await fake.changes == ["approve(comment: \"\") abc", "requestChanges(comment: \"Add a test\") abc"])
}

@MainActor
@Test func aNewIssueKeepsItsTextUntilItIsCreated() async throws {
    let fake = FakeGitHub()
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    #expect(model.newItem() == nil)
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    let new = try #require(model.newItem())
    #expect(!new.canSubmit)
    new.title = " Crash "
    new.body = "Steps"

    await fake.setChangeFailure(.server("Issues has been disabled in this repository."))
    #expect(await new.submit() == nil)
    #expect(new.failure == "Issues has been disabled in this repository.")
    #expect(new.title == " Crash " && new.body == "Steps")

    await fake.setChangeFailure(nil)
    #expect(await new.submit() == WorkItemID(repository: "acme/web", number: 20))
    #expect(await fake.changes == ["issue Crash | Steps"])
}

@MainActor
@Test func aNewPullRequestNeedsTwoDifferentBranches() async throws {
    let fake = FakeGitHub()
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    model.filter.kind = .pullRequest
    let new = try #require(model.newItem())
    new.title = "Fix"
    await new.loadBranches()
    #expect(new.target == "main")
    #expect(!new.canSubmit)
    new.source = "main"
    #expect(!new.canSubmit)
    new.source = "fix"
    #expect(await new.submit()?.number == 21)
    #expect(await fake.changes == ["pull Fix | fix > main"])
}

private func makePull(head: String = "abc", checks: [WorkItemCheck] = []) -> WorkItemDetail {
    WorkItemDetail(
        id: WorkItemID(repository: "acme/web", number: 7), kind: .pullRequest, title: "Fix", state: .open, author: "bob",
        createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0),
        headSHA: head, checks: checks
    )
}

@MainActor
@Test func theMergeMethodChosenLastIsOfferedFirst() async {
    let fake = FakeGitHub()
    await fake.setDetailResult(.success(makePull()))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    let first = model.closing(makePull(), by: .merge, localWork: LocalWork())
    #expect(!first.canSubmit)
    await first.load()
    #expect(first.method == .merge)
    first.method = .squash
    #expect(await first.submit())
    #expect(await fake.changes == ["squash abc"])

    let second = model.closing(makePull(), by: .merge, localWork: LocalWork())
    await second.load()
    #expect(second.method == .squash)

    // A method that is no longer allowed is not offered.
    await fake.set(options: MergeOptions(methods: [.rebase]))
    await second.load()
    #expect(second.method == .rebase)
}

@MainActor
@Test func aBlockedPullRequestCannotBeMerged() async {
    let fake = FakeGitHub()
    await fake.set(options: MergeOptions(methods: [.merge], blocker: .reviewRequired))
    await fake.setDetailResult(.success(makePull()))
    let closing = WorkItemModel(github: fake, cache: InMemoryWorkItemCache()).closing(makePull(), by: .merge, localWork: LocalWork())
    await closing.load()
    #expect(!closing.canSubmit)
    #expect(await !closing.submit())
    #expect(await fake.changes.isEmpty)
}

@MainActor
@Test func aRefusedMergeIsReportedAsNotDone() async {
    let fake = FakeGitHub(detailResult: .success(makePull()))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    let closing = model.closing(makePull(), by: .merge, localWork: LocalWork())
    await closing.load()
    closing.method = .squash
    await fake.setChangeFailure(.server("Head branch was modified"))

    // The caller only ends the session and removes the worktree after `true`.
    #expect(await !closing.submit())
    #expect(closing.failure == "Head branch was modified")
    let next = model.closing(makePull(), by: .merge, localWork: LocalWork())
    await next.load()
    #expect(next.method == .merge)
}

@MainActor
@Test func closingAndReopening() async {
    let fake = FakeGitHub(detailResult: .success(makePull()))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    let closing = model.closing(makePull(), by: .close, localWork: LocalWork())
    await closing.load()
    #expect(closing.options == nil)
    #expect(await closing.submit())
    await model.reopen(makePull().id)
    #expect(await fake.changes == ["close", "reopen"])
}

@MainActor
@Test func theMergeConfirmationShowsTheCurrentState() async {
    let current = makePull(head: "new", checks: [WorkItemCheck(name: "test", status: .failed)])
    let fake = FakeGitHub(detailResult: .success(current))
    let closing = WorkItemModel(github: fake, cache: InMemoryWorkItemCache()).closing(makePull(), by: .merge, localWork: LocalWork())
    await closing.load()
    #expect(closing.item.ciStatus == .failed)
    #expect(closing.hasNewCommits)
    #expect(await closing.submit())
    #expect(await fake.changes == ["merge new"])
}

@MainActor
@Test func theSessionOfAnIssueEndsOnlyWhenItsWorkIsDone() {
    let model = WorkItemModel(github: FakeGitHub(), cache: InMemoryWorkItemCache())
    let work = LocalWork(liveSession: .running, sessionItem: WorkItemID(repository: "acme/web", number: 4))
    #expect(model.closing(makePull(), by: .merge, localWork: work).endsSession)
    let closing = model.closing(makePull(), by: .close, localWork: work)
    #expect(!closing.endsSession)
    closing.removesWorktree = true
    #expect(closing.endsSession)
}

@MainActor
@Test func aListFetchedBeforeAChangeIsNotShown() async {
    let id = WorkItemID(repository: "acme/web", number: 1)
    let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let fake = FakeGitHub(itemsResult: .success([makeSummary(number: 1, title: "Before")]), detailResult: .success(makeDetail(number: 1)))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    model.setActiveRepository(web)
    await fake.blockNextFetchCall()
    let running = Task { await model.sync(repository: web, trigger: .periodic) }
    await fake.waitUntilFetchStarted()

    await model.reopen(id)
    await fake.releaseBlockedFetch()
    await running.value
    #expect(await fake.itemCalls.count == 2)
}

@MainActor
@Test func refreshingAChangedItemDoesNotNavigate() async {
    let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let api = Repository(fullName: "acme/api", localPath: "/tmp/api")
    let model = WorkItemModel(
        github: FakeGitHub(detailResult: .success(makeDetail(number: 4))), cache: InMemoryWorkItemCache()
    )
    model.setActiveRepository(web)
    await model.openItem(WorkItemID(repository: "acme/web", number: 4))
    model.setActiveRepository(api)
    await model.refresh(WorkItemID(repository: "acme/web", number: 4))
    #expect(model.activeRepository == api)
    #expect(model.selectedItemID == nil)
}

@MainActor
@Test func theOpenItemIsRefreshedPeriodically() async {
    let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
    let fake = FakeGitHub(detailResult: .success(makeDetail(number: 4)))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache())
    model.setActiveRepository(web)
    await model.openItem(WorkItemID(repository: "acme/web", number: 4))
    await fake.setDetailResult(.success(makeDetail(number: 4, title: "Changed on GitHub")))
    await model.sync(repository: web, trigger: .periodic)
    #expect(model.detail?.title == "Changed on GitHub")
}

@MainActor
@Test func statesAreReadInAnyRepositoryAndLeaveOutFailures() async {
    let fake = FakeGitHub(itemsResult: .success([]))
    let clock = TestClock(Date(timeIntervalSince1970: 500))
    let model = WorkItemModel(github: fake, cache: InMemoryWorkItemCache(), now: clock.callAsFunction)
    model.setActiveRepository(Repository(fullName: "acme/web", localPath: "/tmp/web"))
    let ids = [("acme/web", 1), ("acme/api", 2), ("acme/api", 3)].map { WorkItemID(repository: $0.0, number: $0.1) }

    await fake.set(states: [ids[0]: .failure(.offline), ids[1]: .success(.closed), ids[2]: .success(.merged)])
    #expect(await model.states(of: ids) == [ids[1]: .closed, ids[2]: .merged])
    #expect(model.syncFailure == nil)

    // At GitHub's limit, nothing more is asked until it is lifted.
    await fake.set(states: [ids[0]: .failure(.rateLimited(until: Date(timeIntervalSince1970: 600))), ids[1]: .success(.closed)])
    #expect(await model.states(of: ids).isEmpty)
    #expect(await model.states(of: ids).isEmpty)
    #expect(await fake.stateCalls.count == 4)
}
