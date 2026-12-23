import Domain
import Foundation
import SessionFeature
import Testing

final class FakeProcess: TerminalProcess, @unchecked Sendable {
    let events: AsyncStream<TerminalEvent>
    let continuation: AsyncStream<TerminalEvent>.Continuation
    private let lock = NSLock()
    private var _sent: [Data] = []
    private var _terminated = false

    init() { (events, continuation) = AsyncStream.makeStream() }

    var sent: [Data] { lock.withLock { _sent } }
    var terminated: Bool { lock.withLock { _terminated } }

    func send(_ input: Data) { lock.withLock { _sent.append(input) } }
    func resize(to size: TerminalSize) {}
    func terminate() async {
        lock.withLock { _terminated = true }
        exit(.signal(9))
    }

    func print(_ text: String) { continuation.yield(.output(Data(text.utf8))) }
    func exit(_ exit: TerminalExit) {
        continuation.yield(.exit(exit))
        continuation.finish()
    }
}

/// Understands one signal per output: the name of the state.
struct FakeSignalReader: AgentSignalReader {
    mutating func read(_ output: Data) -> [AgentSignal] {
        let signals: [String: AgentSignal] = [
            "<idle>": .idle, "<working>": .working, "<approval>": .waitingForApproval, "<question>": .waitingForAnswer, "<done>": .done,
        ]
        return signals[String(decoding: output, as: UTF8.self)].map { [$0] } ?? []
    }
}

actor Gate {
    private var isClosed = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func close() { isClosed = true }
    func open() {
        isClosed = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
    func pass() async {
        if isClosed { await withCheckedContinuation { waiting.append($0) } }
    }
}

final class FakeAgent: AgentRunner, @unchecked Sendable {
    var executable: String? = "/bin/devin"
    var failure: GitError?
    private(set) var launches: [AgentLaunch] = []
    private(set) var processes: [FakeProcess] = []

    private(set) var requestedPaths: [String?] = []
    func locateExecutable(preferredPath: String?) async -> String? {
        requestedPaths.append(preferredPath)
        return executable
    }
    func start(_ launch: AgentLaunch) throws -> any TerminalProcess {
        if let failure { throw failure }
        launches.append(launch)
        processes.append(FakeProcess())
        return processes.last!
    }
    var stored: [AgentConversation]? = []
    private let gate = Gate()

    /// Keeps launches waiting, as a slow network or CLI would.
    func holdLaunches() async { await gate.close() }
    func releaseLaunches() async { await gate.open() }

    func conversations(in directory: String, executablePath: String) async -> [AgentConversation]? {
        await gate.pass()
        return stored
    }
    func signalReader() -> any AgentSignalReader { FakeSignalReader() }
    func keys(for approval: AgentApproval) -> Data { Data(approval == .approve ? "\r".utf8 : "\u{1B}".utf8) }
}

final class InMemoryRecordStore: SessionRecordStore {
    var records: [SessionRecord] = []
    func load() -> [SessionRecord] { records }
    func save(_ records: [SessionRecord]) { self.records = records }
}

@MainActor
struct RunFixture {
    let agent = FakeAgent()
    let git = FakeWorktrees()
    let records = InMemoryRecordStore()
    let worktrees: WorktreeModel
    let model: SessionModel

    init() {
        worktrees = WorktreeModel(git: git, store: InMemoryWorktreeStore())
        model = Self.model(self.agent, git, worktrees, records)
    }

    /// Ferv after a restart: only what was stored is left.
    func restarted() -> SessionModel { Self.model(agent, git, worktrees, records) }

    private static func model(
        _ agent: FakeAgent, _ git: FakeWorktrees, _ worktrees: WorktreeModel, _ records: InMemoryRecordStore
    ) -> SessionModel {
        SessionModel(
            settings: Settings(), worktrees: worktrees, git: git, agent: agent, draftStore: InMemoryDraftStore(),
            recordStore: records, conversationPollInterval: .milliseconds(20)
        )
    }

    /// Assigns and runs an issue.
    func run(_ issue: WorkItemDetail = makeIssue()) async throws -> (LiveSession, FakeProcess) {
        await model.openDraft(for: issue, in: web)
        await model.run(issue.id, in: web)
        return (try #require(model.sessions[issue.id]), try #require(agent.processes.last))
    }
}

/// Waits until the main actor has processed the events sent so far.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(condition())
}

@MainActor
@Test func runningCreatesTheWorktreeAndLaunchesTheCLIInIt() async throws {
    let fixture = RunFixture()
    let (session, _) = try await fixture.run()

    let launch = try #require(fixture.agent.launches.first)
    #expect(launch.directory == "/tmp/web/.worktrees/issue-4")
    #expect(launch.executablePath == "/bin/devin")
    guard case .prompt(let prompt) = launch.start else { Issue.record("Expected a prompt"); return }
    #expect(prompt.contains("Implement Issue #4"))
    #expect(session.worktree.branch == "feat/issue-4")
    #expect(session.status == .unknown)
    #expect(fixture.model.drafts[item] == nil)
    #expect(fixture.model.liveSessions.map(\.id) == [session.id])
    #expect(fixture.model.isInUse(session.worktree))
}

@MainActor
@Test func statusFollowsTheSignalsUntilTheProcessExits() async throws {
    let (session, process) = try await RunFixture().run()

    process.print("<idle>")
    await eventually { session.status == .ready }
    process.print("<working>")
    await eventually { session.status == .running }
    process.print("<approval>")
    await eventually { session.status == .waitingForApproval }
    process.print("<idle>")
    await eventually { session.status == .ready }
    process.print("<working>")
    process.exit(.code(1))
    await eventually { session.status == .stopped }
    #expect(session.exit == .code(1))
    #expect(session.failed)
}

@MainActor
@Test func approvalButtonsAreSafe() async throws {
    let (session, process) = try await RunFixture().run()
    session.answer(.approve)
    session.answer(.deny)
    #expect(process.sent.isEmpty)

    process.print("<approval>")
    await eventually { session.canApprove }
    // The emulator answers questions from the CLI without the user doing anything.
    session.typed("\u{1B}[12;40R")
    session.typed("\u{1B}[O")
    #expect(session.canApprove)

    session.answer(.approve)
    session.answer(.approve)
    session.answer(.deny)
    #expect(process.sent.filter { $0 == Data("\r".utf8) }.count == 1)
    #expect(!process.sent.contains(Data([0x1B])))

    process.print("<working>")
    process.print("<approval>")
    await eventually { session.canApprove }
    session.typed("\u{1B}[B")
    #expect(!session.canApprove)
    let count = process.sent.count
    session.answer(.approve)
    #expect(process.sent.count == count)
    session.answer(.deny)
    #expect(process.sent.last == Data([0x1B]))

    process.print("<question>")
    await eventually { session.status == .waitingForAnswer }
    session.answer(.approve)
    session.answer(.deny)
    #expect(process.sent.count == count + 1)
}

@MainActor
@Test func parallelSessionsDoNotMix() async throws {
    let fixture = RunFixture()
    let (first, firstProcess) = try await fixture.run()
    let (second, secondProcess) = try await fixture.run(makeIssue(number: 5))

    firstProcess.print("first output")
    secondProcess.print("second output")
    firstProcess.print("<approval>")
    secondProcess.print("<done>")
    await eventually { first.status == .waitingForApproval && second.status == .completed }

    #expect(first.screenText.contains("first output"))
    #expect(!first.screenText.contains("second output"))
    #expect(second.screenText.contains("second output"))
    #expect(first.worktree.path != second.worktree.path)
    #expect(fixture.model.liveSessions.count == 2)
}

@MainActor
@Test func reassigningKeepsTheOldSessionUntilTheNewOneRuns() async throws {
    let fixture = RunFixture()
    let (old, oldProcess) = try await fixture.run()

    await fixture.model.openDraft(for: makeIssue(), in: web)
    #expect(fixture.model.drafts[item]?.reusedWorktreePath == old.worktree.path)
    #expect(!fixture.model.sessionsInFront.contains(item))
    fixture.model.showSession(true, for: item)
    #expect(fixture.model.drafts[item] != nil)
    fixture.model.discardDraft(item)
    #expect(fixture.model.sessions[item]?.id == old.id)
    #expect(!oldProcess.terminated)

    let (new, _) = try await fixture.run()
    #expect(oldProcess.terminated)
    #expect(new.id != old.id)
    #expect(new.worktree == old.worktree)
    #expect(fixture.model.liveSessions.map(\.id) == [new.id])
    #expect(!old.failed)
}

@MainActor
@Test func aFailedLaunchKeepsTheDraftAndItsWorktree() async throws {
    let fixture = RunFixture()
    fixture.agent.executable = nil
    await fixture.model.openDraft(for: makeIssue(), in: web)
    await fixture.model.run(item, in: web)
    #expect(fixture.model.launchFailures[item] == "Devin CLI was not found. Check its path in Settings.")
    #expect(fixture.worktrees.worktrees.isEmpty)

    // Correcting the settings is enough; the draft does not have to be made again.
    fixture.model.settings.cliProfile.binary = "/opt/devin"
    fixture.agent.executable = "/bin/devin"
    fixture.agent.failure = .failed("posix_spawn failed")
    await fixture.model.run(item, in: web)
    #expect(fixture.model.launchFailures[item] == "posix_spawn failed")
    #expect(fixture.agent.requestedPaths == ["devin", "/opt/devin"])
    #expect(fixture.model.sessions.isEmpty)

    fixture.agent.failure = nil
    await fixture.model.run(item, in: web)
    #expect(fixture.model.sessions[item] != nil)
    #expect(fixture.model.launchFailures[item] == nil)
    #expect(fixture.worktrees.worktrees.count == 1)
}

@MainActor
@Test func aWorktreeIsNotRemovedAndUsedAtTheSameTime() async throws {
    let fixture = RunFixture()
    let (session, process) = try await fixture.run()
    await fixture.git.set(unsaved: UnsavedWork(uncommittedFiles: ["a"]), at: session.worktree.path)
    await fixture.worktrees.requestRemoval(of: session.worktree, in: web)
    #expect(fixture.worktrees.pendingRemoval == nil)

    process.exit(.code(0))
    await eventually { !session.isLive }
    await fixture.worktrees.requestRemoval(of: session.worktree, in: web)
    #expect(fixture.worktrees.pendingRemoval != nil)
    await fixture.model.openDraft(for: makeIssue(), in: web)
    await fixture.model.run(item, in: web)
    #expect(fixture.model.launchFailures[item] == "The worktree is being removed.")
    #expect(fixture.agent.launches.count == 1)
}

@MainActor
private func makePullRequest(number: Int = 7, ci: WorkItemCIStatus = .passed, fork: Bool = false) -> WorkItemDetail {
    WorkItemDetail(
        id: WorkItemID(repository: "acme/web", number: number), kind: .pullRequest, title: "Fix", state: .open, author: "bob",
        createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0),
        sourceBranch: "fix/crash", targetBranch: "main", isFromFork: fork,
        checks: [WorkItemCheck(name: "test", status: ci)]
    )
}

@MainActor
@Test func aPullRequestRunsOnItsOwnBranch() async throws {
    let fixture = RunFixture()
    await fixture.git.set(branches: ["main", "fix/crash"])
    let (session, _) = try await fixture.run(makePullRequest())

    #expect(session.worktree.branch == "fix/crash")
    #expect(session.worktree.path == "/tmp/web/.worktrees/pr-7")
}

@MainActor
@Test func thePresetFollowsTheChecks() async {
    let fixture = RunFixture()
    await fixture.model.openDraft(for: makePullRequest(number: 7, ci: .failed), in: web)
    await fixture.model.openDraft(for: makePullRequest(number: 8, ci: .running), in: web)
    let draft = { fixture.model.drafts[WorkItemID(repository: "acme/web", number: $0)] }

    #expect(draft(7)?.preset == .prCI)
    #expect(draft(7)?.prompt.contains("failed (test)") == true)
    #expect(draft(8)?.preset == .prReview)
    #expect(fixture.model.templates(for: draft(7)!).map(\.id) == [.prReview, .prCI, .prRebase, .prCustom])
}

@MainActor
@Test func pullRequestsFromForksCannotBeAssigned() async {
    let fixture = RunFixture()
    let pull = makePullRequest(fork: true)
    await fixture.model.openDraft(for: pull, in: web)
    #expect(fixture.model.drafts.isEmpty)
    #expect(fixture.model.assignmentBlocker(for: pull) == "Pull requests from forks cannot be assigned.")
}

@MainActor
@Test func aPullRequestUsesTheWorktreeItWasCreatedFrom() async throws {
    let fixture = RunFixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)
    fixture.model.setBranch("fix/crash", for: item)
    await fixture.model.run(item, in: web)
    let issueSession = try #require(fixture.model.sessions[item])
    let pull = makePullRequest()

    await fixture.model.openDraft(for: pull, in: web)
    #expect(fixture.model.drafts[pull.id]?.reusedWorktreePath == issueSession.worktree.path)
    await fixture.model.run(pull.id, in: web)
    #expect(fixture.model.launchFailures[pull.id] == "The session of #4 is using this worktree. End it first.")
    #expect(await fixture.git.fastForwarded.isEmpty)

    await issueSession.end()
    await fixture.model.run(pull.id, in: web)
    #expect(fixture.model.sessions[pull.id]?.worktree == issueSession.worktree)
    #expect(await fixture.git.fastForwarded == [issueSession.worktree.path])
}

@MainActor
@Test func finishingAnItemEndsItsSessionAndAsksBeforeLosingWork() async throws {
    let fixture = RunFixture()
    let (session, process) = try await fixture.run()
    process.print("<working>")
    await eventually { session.status == .running }
    await fixture.model.openDraft(for: makeIssue(), in: web)
    let work = fixture.model.localWork(for: makeIssue(), in: web)
    #expect(work == LocalWork(hasDraft: true, liveSession: .running, sessionItem: item, worktree: session.worktree))

    await fixture.git.set(unsaved: UnsavedWork(uncommittedFiles: ["a"]), at: session.worktree.path)
    await fixture.model.finish(item, endingSessionOf: work.sessionItem, removing: work.worktree, in: web)

    #expect(process.terminated)
    #expect(fixture.model.drafts.isEmpty)
    #expect(fixture.worktrees.pendingRemoval?.worktree == session.worktree)
    #expect(await fixture.git.discarded.isEmpty)
}

@MainActor
private final class FakeNotifier: SessionNotifying {
    var isAppActive = false
    private(set) var permissionRequests = 0
    private(set) var shown: [String] = []
    private(set) var current: [WorkItemID: String] = [:]

    func requestPermission() { permissionRequests += 1 }
    func notify(_ item: WorkItemID, title: String, body: String) {
        shown.append("\(title): \(body)")
        current[item] = body
    }
    func withdraw(_ item: WorkItemID) { current[item] = nil }
}

@MainActor
@Test func notificationsAreShownOncePerRequestWhileFervIsInTheBackground() async throws {
    let fixture = RunFixture()
    let notifier = FakeNotifier()
    fixture.model.notifier = notifier
    await fixture.model.openDraft(for: makeIssue(), in: web)
    #expect(notifier.permissionRequests == 0)
    let (session, process) = try await fixture.run()
    #expect(notifier.permissionRequests == 1)
    let signal = { (output: String, status: SessionStatus) in
        process.print(output)
        await eventually { session.status == status }
    }

    await signal("<working>", .running)
    await signal("<approval>", .waitingForApproval)
    // The CLI repeats the signal while the same request is open.
    process.print("<approval>")
    process.print("text")
    await eventually { session.screenText.contains("text") }
    #expect(notifier.shown == ["acme/web #4: The agent is waiting for your approval. (feat/issue-4)"])

    await signal("<working>", .running)
    #expect(notifier.current.isEmpty)
    await signal("<question>", .waitingForAnswer)
    await signal("<done>", .completed)
    #expect(notifier.shown.count == 3)
    #expect(notifier.current[item]?.hasPrefix("The agent has finished.") == true)

    // In front, Ferv only clears what is out of date.
    notifier.isAppActive = true
    await signal("<approval>", .waitingForApproval)
    #expect(notifier.shown.count == 3)
    #expect(notifier.current.isEmpty)
}

@MainActor
@Test func aPullRequestKnowsTheSessionOfTheIssueItCameFrom() async throws {
    let fixture = RunFixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)
    fixture.model.setBranch("fix/crash", for: item)
    await fixture.model.run(item, in: web)
    let session = try #require(fixture.model.sessions[item])
    let pull = makePullRequest()

    let work = fixture.model.localWork(for: pull, in: web)
    #expect(work.sessionItem == item)
    #expect(work.worktree == session.worktree)
    // A fork can use the same branch name by chance.
    #expect(fixture.model.localWork(for: makePullRequest(fork: true), in: web) == LocalWork())

    await fixture.model.finish(pull.id, endingSessionOf: work.sessionItem, removing: work.worktree, in: web)
    #expect(!session.isLive)
    #expect(fixture.worktrees.worktrees.isEmpty)
}

@MainActor
@Test func closingAnItemStopsASessionThatIsAboutToStart() async throws {
    let fixture = RunFixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)
    await fixture.agent.holdLaunches()
    let running = Task { await fixture.model.run(item, in: web) }
    await eventually { fixture.model.launching.contains(item) }
    let work = fixture.model.localWork(for: makeIssue(), in: web)
    #expect(work.liveSession == .unknown && work.sessionItem == item)

    let finishing = Task { await fixture.model.finish(item, endingSessionOf: item, removing: nil, in: web) }
    try await Task.sleep(for: .milliseconds(20))
    await fixture.agent.releaseLaunches()
    await running.value
    await finishing.value

    #expect(fixture.agent.launches.isEmpty)
    #expect(fixture.model.sessions.isEmpty && fixture.model.drafts.isEmpty)
}

@MainActor
@Test(arguments: [("<done>", SessionStatus.completed), ("<idle>", .ready)])
func anIdleSessionEndsWhenItsItemIsClosed(signal: String, status: SessionStatus) async throws {
    let fixture = RunFixture()
    let (session, process) = try await fixture.run()
    process.print(signal)
    await eventually { session.status == status }

    fixture.model.updateItemStates([item: .open])
    fixture.model.updateItemStates([WorkItemID(repository: "acme/api", number: 4): .closed])
    #expect(!session.endsWhenIdle)
    fixture.model.updateItemStates([item: .closed])
    await eventually { !session.isLive }

    #expect(process.terminated && session.endedWithItem && !session.failed)
    #expect(fixture.model.status(of: item) == .stopped)
    #expect(fixture.worktrees.worktrees == [session.worktree])
}

@MainActor
@Test func aWorkingSessionEndsOnlyAfterTheAgentHasFinished() async throws {
    let fixture = RunFixture()
    let notifier = FakeNotifier()
    fixture.model.notifier = notifier
    let (session, process) = try await fixture.run()
    // Without a known state, ending the CLI could interrupt work.
    fixture.model.updateItemStates([item: .closed])
    #expect(session.endsWhenIdle)

    let busy: [(String, SessionStatus)] = [
        ("<working>", .running), ("<approval>", .waitingForApproval), ("<question>", .waitingForAnswer), ("<working>", .running),
    ]
    for (signal, status) in busy {
        process.print(signal)
        await eventually { session.status == status }
        fixture.model.updateItemStates([item: .closed])
        try await Task.sleep(for: .milliseconds(20))
        #expect(!process.terminated)
    }

    process.print("<done>")
    await eventually { !session.isLive }
    #expect(process.terminated)
    // The user has not seen yet that the agent finished.
    #expect(notifier.current[item]?.hasPrefix("The agent has finished.") == true)
}

@MainActor
@Test func aSessionContinuesWhenItsItemIsReopened() async throws {
    let fixture = RunFixture()
    let (session, process) = try await fixture.run()
    process.print("<working>")
    await eventually { session.status == .running }
    fixture.model.updateItemStates([item: .closed])
    fixture.model.updateItemStates([item: .open])
    process.print("<done>")
    await eventually { session.status == .completed }
    try await Task.sleep(for: .milliseconds(20))
    #expect(!process.terminated)

    fixture.model.updateItemStates([item: .merged])
    await eventually { !session.isLive }
}
