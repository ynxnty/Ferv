import Domain
import Foundation
import Observation

/// Prepares and runs Sessions for issues and pull requests.
@MainActor
@Observable
public final class SessionModel {
    /// Why a draft cannot run.
    public enum RunBlocker: Equatable {
        case emptyPrompt
        case emptyBranch
        /// A saved worktree already uses the branch.
        case usedByWorktree
        case branchExists
    }

    /// The user's settings. Untouched drafts follow changes to the language and templates.
    public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            regenerateUntouchedPrompts()
        }
    }

    public private(set) var drafts: [WorkItemID: SessionDraft]
    /// The latest Session of each item. A draft can exist next to it while re-assigning.
    public private(set) var sessions: [WorkItemID: LiveSession] = [:]
    /// What is remembered about each item's latest Session, including ones from earlier runs of Ferv.
    public private(set) var records: [WorkItemID: SessionRecord]
    /// Items that show their Session although a draft to replace it exists.
    public private(set) var sessionsInFront: Set<WorkItemID> = []
    /// Items whose worktree and CLI are being prepared.
    public private(set) var launching: Set<WorkItemID> = []
    /// Why the last attempt to run an item's draft failed.
    public private(set) var launchFailures: [WorkItemID: String] = [:]
    /// Local branch names by repository, to find conflicts before running.
    private var branches: [Repository.ID: Set<String>] = [:]

    private let worktrees: WorktreeModel
    private let git: any GitWorktrees
    private let agent: any AgentRunner
    private let draftStore: any SessionDraftStore
    private let recordStore: any SessionRecordStore
    /// Set by the app. Without it, Sessions work the same but nothing is announced.
    public weak var notifier: (any SessionNotifying)?
    private var isQuitting = false
    /// Items that were merged or closed while their CLI was about to start.
    private var abandonedLaunches: Set<WorkItemID> = []
    private var conversationLookups: [LiveSession.ID: @MainActor () async -> Void] = [:]
    private let conversationPollInterval: Duration

    public init(
        settings: Settings, worktrees: WorktreeModel, git: any GitWorktrees, agent: any AgentRunner,
        draftStore: any SessionDraftStore, recordStore: any SessionRecordStore,
        conversationPollInterval: Duration = .seconds(10)
    ) {
        self.settings = settings
        self.worktrees = worktrees
        self.git = git
        self.agent = agent
        self.draftStore = draftStore
        self.recordStore = recordStore
        self.conversationPollInterval = conversationPollInterval
        records = Dictionary(recordStore.load().map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        drafts = Dictionary(draftStore.load().map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        regenerateUntouchedPrompts()
        worktrees.isInUse = { [weak self] in self?.isInUse($0) ?? false }
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(settings.language, text, vars)
    }

    /// The configured CLI Profile, followed by the same one with every other permission mode.
    public var selectableProfiles: [CLIProfile] {
        let profile = settings.cliProfile
        return [profile] + PermissionMode.allCases.filter { $0 != profile.permissionMode }.map { mode in
            var other = profile
            other.permissionMode = mode
            return other
        }
    }

    // MARK: - Drafts

    /// Why an item cannot be assigned, or nil if it can.
    public func assignmentBlocker(for item: WorkItemDetail) -> String? {
        // Its commits would have to be pushed to another repository, and its code comes from outside.
        item.isFromFork ? translate("Pull requests from forks cannot be assigned.") : nil
    }

    /// The saved worktrees an item can run in, newest first. A pull request can use the one it was created from.
    public func reusableWorktrees(for id: WorkItemID, sourceBranch: String?, in repository: Repository) -> [SavedWorktree] {
        guard let sourceBranch else { return worktrees.saved(for: id) }
        return worktrees.worktree(usingBranch: sourceBranch, in: repository).map { [$0] } ?? []
    }

    /// Opens the draft of an item. An existing draft is kept as it is, apart from an explicitly chosen profile.
    public func openDraft(for item: WorkItemDetail, in repository: Repository, profile: CLIProfile? = nil) async {
        guard item.state.isOpen, assignmentBlocker(for: item) == nil else { return }
        sessionsInFront.remove(item.id)
        if drafts[item.id] != nil {
            if let profile { update(item.id) { $0.profile = profile } }
            await refreshBranches(in: repository)
            return
        }
        await refreshBranches(in: repository)
        guard drafts[item.id] == nil else { return }

        let saved = reusableWorktrees(for: item.id, sourceBranch: item.sourceBranch, in: repository).first
        let branch = item.sourceBranch ?? saved?.branch ?? unusedBranch(for: item.id, in: repository)
        let preset: PresetID = item.kind == .issue ? .issueImplement : (item.ciStatus == .failed ? .prCI : .prReview)
        var draft = SessionDraft(
            itemID: item.id,
            kind: item.kind,
            profile: profile ?? settings.cliProfile,
            reusedWorktreePath: saved?.path,
            branch: branch,
            preset: preset,
            input: PromptInput(item: item, branch: branch)
        )
        draft.prompt = generatedPrompt(for: draft)
        drafts[item.id] = draft
        saveDrafts()
    }

    /// Switches between an item's Session and the draft that is going to replace it.
    public func showSession(_ shows: Bool, for id: WorkItemID) {
        if shows { sessionsInFront.insert(id) } else { sessionsInFront.remove(id) }
    }

    /// Discards the draft. A Session it was going to replace is shown again.
    public func discardDraft(_ id: WorkItemID) {
        guard !launching.contains(id) else { return }
        drafts[id] = nil
        launchFailures[id] = nil
        saveDrafts()
    }

    public func setProfile(_ profile: CLIProfile, for id: WorkItemID) {
        update(id) { $0.profile = profile }
    }

    public func setPrompt(_ prompt: String, for id: WorkItemID) {
        guard drafts[id]?.prompt != prompt else { return }
        update(id) {
            $0.prompt = prompt
            $0.isPromptEdited = true
        }
    }

    /// Replaces the prompt with a preset, including text the user has edited.
    public func selectPreset(_ preset: PresetID, for id: WorkItemID) {
        update(id) {
            $0.preset = preset
            $0.isPromptEdited = false
        }
        regeneratePrompt(id)
    }

    /// Changes the branch while it is being typed. Call `finishBranch` once the name is complete.
    public func setBranch(_ branch: String, for id: WorkItemID) {
        guard drafts[id] != nil, drafts[id]?.branch != branch else { return }
        update(id) { $0.branch = branch }
        if drafts[id]?.isPromptEdited == false { finishBranch(for: id) }
    }

    /// Mentions the new branch in the prompt instead of the previous one.
    /// Edited prompts are not touched while typing: a partial name can match other branches in the text.
    public func finishBranch(for id: WorkItemID) {
        guard let draft = drafts[id] else { return }
        let branch = draft.branch.trimmingCharacters(in: .whitespaces)
        guard !branch.isEmpty, branch != draft.input.branch else { return }
        update(id) {
            // Only the quoted form is certain to mean the branch.
            if $0.isPromptEdited {
                $0.prompt = $0.prompt.replacingOccurrences(of: "`\($0.input.branch)`", with: "`\(branch)`")
            }
            $0.input.branch = branch
        }
        if !draft.isPromptEdited { regeneratePrompt(id) }
    }

    /// Chooses between a saved worktree and a new branch.
    public func reuseWorktree(_ worktree: SavedWorktree?, for id: WorkItemID, in repository: Repository) {
        guard drafts[id] != nil, drafts[id]?.reusedWorktreePath != worktree?.path else { return }
        update(id) { $0.reusedWorktreePath = worktree?.path }
        guard drafts[id]?.kind == .issue else { return }
        setBranch(worktree?.branch ?? unusedBranch(for: id, in: repository), for: id)
        finishBranch(for: id)
    }

    public func templates(for draft: SessionDraft) -> [PromptTemplate] {
        settings.templates(for: settings.language).filter { $0.target == draft.kind.workType }
    }

    public func runBlocker(for draft: SessionDraft, in repository: Repository) -> RunBlocker? {
        if draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyPrompt }
        // The branch of a pull request is given, and meant to exist.
        if draft.reusedWorktreePath != nil || draft.kind == .pullRequest { return nil }
        let branch = draft.branch.trimmingCharacters(in: .whitespaces)
        if branch.isEmpty { return .emptyBranch }
        if worktrees.worktree(usingBranch: branch, in: repository) != nil { return .usedByWorktree }
        if branches[repository.id]?.contains(branch) == true { return .branchExists }
        return nil
    }

    public func message(for blocker: RunBlocker, branch: String) -> String {
        switch blocker {
        case .emptyPrompt: return translate("Write a prompt to run the session.")
        case .emptyBranch: return translate("Enter a branch name.")
        case .usedByWorktree: return translate("Matches saved worktree branch. Use another name or reuse it.")
        case .branchExists: return translate("The branch {{branch}} already exists.", ["branch": branch])
        }
    }

    /// Forgets worktrees that were removed: drafts stop reusing them, and stopped Sessions cannot continue without them.
    public func dropMissingWorktrees(in repository: Repository) {
        let paths = Set(worktrees.worktrees.map(\.path))
        let gone = records.values.filter {
            $0.itemID.belongs(to: repository) && !paths.contains($0.worktree.path)
                && sessions[$0.itemID]?.isLive != true && !launching.contains($0.itemID)
        }
        if !gone.isEmpty {
            for record in gone {
                records[record.itemID] = nil
                sessions[record.itemID] = nil
                launchFailures[record.itemID] = nil
            }
            saveRecords()
        }
        for draft in drafts.values where draft.itemID.belongs(to: repository) {
            if let path = draft.reusedWorktreePath, !paths.contains(path) {
                reuseWorktree(nil, for: draft.itemID, in: repository)
            }
        }
    }

    public func refreshBranches(in repository: Repository) async {
        if let names = try? await git.branches(in: repository) { branches[repository.id] = names }
    }

    // MARK: - Running

    /// Sessions whose CLI is running, newest first.
    public var liveSessions: [LiveSession] {
        sessions.values.filter(\.isLive).sorted { $0.startedAt > $1.startedAt }
    }

    public func isInUse(_ worktree: SavedWorktree) -> Bool { isInUse(worktree, exceptBy: nil) }

    private func isInUse(_ worktree: SavedWorktree, exceptBy id: WorkItemID?) -> Bool {
        sessions.values.contains { $0.isLive && $0.worktree.path == worktree.path && $0.itemID != id }
            || launching.contains { other in
                other != id && (
                    worktree.itemID == other || drafts[other]?.reusedWorktreePath == worktree.path
                        || records[other]?.worktree.path == worktree.path
                )
            }
    }

    /// Prepares the worktree and launches the CLI. The draft stays if anything fails.
    public func run(_ id: WorkItemID, in repository: Repository) async {
        finishBranch(for: id)
        await refreshBranches(in: repository)
        guard let draft = drafts[id], runBlocker(for: draft, in: repository) == nil,
              launching.insert(id).inserted else { return }
        defer { launching.remove(id) }
        launchFailures[id] = nil
        do {
            let profile = withCurrentSetup(draft.profile)
            let executable = try await locateCLI(for: profile)
            let worktree = try await worktree(for: draft, in: repository)
            if let other = sessions.values.first(where: { $0.isLive && $0.itemID != id && $0.worktree.path == worktree.path }) {
                throw LaunchError("The session of #{{id}} is using this worktree. End it first.", ["id": "\(other.itemID.number)"])
            }
            // One item has one running Session. The old one must be gone before the new one uses the worktree.
            await sessions[id]?.end()
            let known = await agent.conversations(in: worktree.path, executablePath: executable)
            try launch(
                SessionRecord(itemID: id, kind: draft.kind, profile: profile, worktree: worktree, startedAt: Date()),
                start: .prompt(draft.prompt), itemState: .open, executable: executable,
                knownConversations: known.map { Set($0.map(\.id)) }
            )
            drafts[id] = nil
            sessionsInFront.remove(id)
            saveDrafts()
        } catch {
            launchFailures[id] = message(for: error)
        }
    }

    private func launch(
        _ record: SessionRecord, start: AgentLaunch.Start, itemState: WorkItemState, executable: String,
        knownConversations: Set<String>?
    ) throws {
        guard !isQuitting, !abandonedLaunches.contains(record.itemID) else { throw CancellationError() }
        let process = try agent.start(AgentLaunch(
            profile: record.profile, executablePath: executable, start: start, directory: record.worktree.path,
            size: TerminalSize(columns: 110, rows: 40)
        ))
        let session = LiveSession(record: record, itemState: itemState, process: process, agent: agent)
        sessions[record.itemID] = session
        records[record.itemID] = record
        saveRecords()
        notifier?.requestPermission()
        session.observeStatus { [weak self, weak session] status in
            if let self, let session { self.announce(status, of: session) }
        }
        let find: @MainActor @Sendable () async -> Void = { [weak self, weak session] in
            guard let self, let session else { return }
            await self.findConversation(of: session, executable: executable, known: knownConversations)
        }
        conversationLookups[session.id] = find
        session.observeStatus { [weak self] status in
            // The user can start another conversation in the terminal, so the ID is checked again at the end of each turn.
            guard let self, self.records[record.itemID]?.conversationID == nil || [.completed, .stopped].contains(status) else { return }
            Task { await find() }
        }
        session.observeStatus { [weak self, weak session] _ in
            if let self, let session { self.endIfDue(session) }
        }
        // Without state signals there are no status changes to wait for.
        Task { [weak self, weak session] in
            while let self, let session, session.isLive, self.records[record.itemID]?.conversationID == nil {
                await find()
                try? await Task.sleep(for: self.conversationPollInterval)
            }
        }
    }

    /// Called once per change of the status, so a request that is still open is not announced again.
    private func announce(_ status: SessionStatus, of session: LiveSession) {
        guard let notifier, sessions[session.itemID]?.id == session.id else { return }
        let text: String
        switch status {
        case .waitingForApproval: text = translate("The agent is waiting for your approval.")
        case .waitingForAnswer: text = translate("The agent has a question.")
        case .completed: text = translate("The agent has finished.")
        // The user has not seen yet that the agent finished before its Session ended.
        case .stopped where session.endedWithItem: return
        case .unknown, .running, .ready, .stopped: return notifier.withdraw(session.itemID)
        }
        // An earlier notification no longer describes the Session, whether or not a new one follows.
        guard !notifier.isAppActive else { return notifier.withdraw(session.itemID) }
        notifier.notify(
            session.itemID, title: "\(session.itemID.repository) #\(session.itemID.number)", body: "\(text) (\(session.worktree.branch))"
        )
    }

    /// The CLI does not announce its conversation ID, so it is looked up in its list of stored conversations.
    private func findConversation(of session: LiveSession, executable: String, known: Set<String>?) async {
        let isCurrent = { self.sessions[session.itemID]?.id == session.id && self.records[session.itemID] != nil }
        guard isCurrent(), let conversations = await agent.conversations(
            in: session.worktree.path, executablePath: executable
        ), isCurrent() else { return }
        // Several exist if the user started another conversation in the terminal. The latest is on screen.
        let own = conversations.filter { conversation in
            // If the list could not be read before launching, only the time tells new conversations from old ones.
            known.map { !$0.contains(conversation.id) } ?? (conversation.lastActivityAt >= session.startedAt.addingTimeInterval(-1))
        }
        guard let latest = own.max(by: { $0.lastActivityAt < $1.lastActivityAt }),
              records[session.itemID]?.conversationID != latest.id else { return }
        records[session.itemID]?.conversationID = latest.id
        saveRecords()
    }

    /// Continues the conversation of a stopped Session.
    /// - Parameter itemState: The state the user saw. Resuming on a closed item is deliberate, so that Session keeps running.
    public func resume(_ id: WorkItemID, itemState: WorkItemState = .open) async {
        guard let record = records[id], sessions[id]?.isLive != true, launching.insert(id).inserted else { return }
        defer { launching.remove(id) }
        launchFailures[id] = nil
        do {
            guard FileManager.default.fileExists(atPath: record.worktree.path) else {
                throw LaunchError("The worktree of this session no longer exists.")
            }
            guard !worktrees.isRemoving(record.worktree) else { throw LaunchError.beingRemoved }
            let profile = withCurrentSetup(record.profile)
            let executable = try await locateCLI(for: profile)
            guard let conversations = await agent.conversations(in: record.worktree.path, executablePath: executable) else {
                throw LaunchError("The CLI's conversations could not be read.")
            }
            guard let conversationID = record.conversationID else {
                throw LaunchError("The CLI had not stored this conversation yet. Assign again to start a new one.")
            }
            // With an unknown ID the CLI would start a new conversation without saying so.
            guard conversations.contains(where: { $0.id == conversationID }) else {
                throw LaunchError("The CLI no longer has this conversation. Assign again to start a new one.")
            }
            let resumed = SessionRecord(
                itemID: id, kind: record.kind, profile: profile, worktree: record.worktree, startedAt: Date(),
                conversationID: conversationID
            )
            let known = Set(conversations.map(\.id)).subtracting([conversationID])
            try launch(
                resumed, start: .resume(conversationID: conversationID), itemState: itemState, executable: executable,
                knownConversations: known
            )
        } catch {
            launchFailures[id] = message(for: error)
        }
    }

    /// An English source string and its values, translated when it is shown.
    private struct LaunchError: Error {
        let text: String
        var values: [String: String] = [:]

        init(_ text: String, _ values: [String: String] = [:]) {
            self.text = text
            self.values = values
        }

        static let beingRemoved = LaunchError("The worktree is being removed.")
    }

    private func message(for error: Error) -> String {
        if let error = error as? LaunchError { return translate(error.text, error.values) }
        return worktrees.message(for: error)
    }

    private func locateCLI(for profile: CLIProfile) async throws -> String {
        guard let path = await agent.locateExecutable(preferredPath: profile.binary) else {
            throw LaunchError("{{name}} was not found. Check its path in Settings.", ["name": profile.name])
        }
        return path
    }

    /// The state to show for an item, or nil if it has no launched Session.
    public func status(of id: WorkItemID) -> SessionStatus? {
        sessions[id]?.status ?? (records[id] == nil ? nil : .stopped)
    }

    /// What merging or closing an item affects on this Mac.
    public func localWork(for item: WorkItemDetail, in repository: Repository) -> LocalWork {
        // The branch name of a fork says nothing about branches of this repository.
        let sourceBranch = item.isFromFork ? nil : item.sourceBranch
        let worktree = records[item.id].flatMap { record in worktrees.worktrees.first { $0.path == record.worktree.path } }
            ?? reusableWorktrees(for: item.id, sourceBranch: sourceBranch, in: repository).first
        let session = sessions[item.id].flatMap { $0.isLive ? $0 : nil }
            ?? liveSessions.first { $0.worktree.path == worktree?.path }
        // A Session that is just being launched counts as working.
        let status = launching.contains(item.id) ? .unknown : session?.status
        return LocalWork(
            hasDraft: drafts[item.id] != nil && !launching.contains(item.id),
            liveSession: status,
            sessionItem: launching.contains(item.id) ? item.id : session?.itemID,
            worktree: worktree
        )
    }

    /// Ends the work on an item that was merged or closed.
    /// Removing the worktree asks for confirmation if unsaved work would be lost.
    /// - Parameter sessionItem: The item whose Session to end, as the user was told.
    public func finish(_ id: WorkItemID, endingSessionOf sessionItem: WorkItemID?, removing worktree: SavedWorktree?, in repository: Repository) async {
        abandonedLaunches.insert(id)
        while launching.contains(id) { try? await Task.sleep(for: .milliseconds(50)) }
        abandonedLaunches.remove(id)
        discardDraft(id)
        if let sessionItem { await sessions[sessionItem]?.end() }
        if let worktree { await worktrees.requestRemoval(of: worktree, in: repository) }
    }

    /// Takes over the states of items on GitHub. The Session of an item that was closed there ends without interrupting work.
    public func updateItemStates(_ states: [WorkItemID: WorkItemState]) {
        for session in liveSessions {
            guard let state = states[session.itemID] else { continue }
            session.updateItemState(state)
            endIfDue(session)
        }
    }

    private func endIfDue(_ session: LiveSession) {
        guard session.isDueToEnd else { return }
        Task {
            await findConversationBeforeEnding(session)
            // Checks again whether it is due: the user may have given the agent more work in the meantime.
            await session.endWithItem()
        }
    }

    // MARK: - Quitting

    /// Whether quitting now could interrupt work.
    public var hasUnfinishedWork: Bool { unfinishedCount > 0 }

    /// The number of Sessions that quitting would interrupt.
    public var unfinishedCount: Int {
        launching.union(liveSessions.filter(\.isBusy).map(\.itemID)).count
    }

    /// Ends every CLI. No other Session can start afterwards.
    public func endAll() async {
        isQuitting = true
        await withTaskGroup(of: Void.self) { group in
            for session in liveSessions {
                group.addTask {
                    await self.findConversationBeforeEnding(session)
                    await session.end()
                }
            }
        }
    }

    /// Finds out which conversation to resume later, but does not wait long for a CLI that does not answer.
    private func findConversationBeforeEnding(_ session: LiveSession) async {
        guard let find = conversationLookups[session.id] else { return }
        let (finished, finish) = AsyncStream.makeStream(of: Void.self)
        Task {
            await find()
            finish.finish()
        }
        let limit = Task {
            try await Task.sleep(for: .seconds(3))
            finish.finish()
        }
        for await _ in finished {}
        limit.cancel()
    }

    private func saveRecords() {
        recordStore.save(records.values.sorted { $0.startedAt < $1.startedAt })
    }

    private func worktree(for draft: SessionDraft, in repository: Repository) async throws -> SavedWorktree {
        if let path = draft.reusedWorktreePath {
            await worktrees.reconcile(with: [repository])
            if let saved = worktrees.worktrees.first(where: { $0.path == path }) {
                guard !worktrees.isRemoving(saved) else { throw LaunchError.beingRemoved }
                if draft.kind == .pullRequest, !isInUse(saved, exceptBy: draft.itemID) {
                    // Without a connection, or with local changes in the way, the agent starts from what is there.
                    try? await git.fastForward(worktree: path, in: repository)
                }
                return saved
            }
            dropMissingWorktrees(in: repository)
            throw LaunchError("The saved worktree no longer exists. Check the new branch and run again.")
        }
        let branch = draft.branch.trimmingCharacters(in: .whitespaces)
        let created = draft.kind == .issue
            ? try await worktrees.create(for: draft.itemID, named: "issue-\(draft.itemID.number)", branch: branch, in: repository)
            : try await worktrees.create(for: draft.itemID, named: "pr-\(draft.itemID.number)", checkingOut: branch, in: repository)
        // If the launch fails, the next attempt uses this worktree instead of another branch.
        update(draft.itemID) { $0.reusedWorktreePath = created.path }
        return created
    }

    // MARK: - Private

    /// `feat/issue-12`, or `feat/issue-12-2` when that is taken.
    private func unusedBranch(for id: WorkItemID, in repository: Repository) -> String {
        let base = "feat/issue-\(id.number)"
        let isTaken = { (name: String) in
            self.branches[repository.id]?.contains(name) == true || self.worktrees.worktree(usingBranch: name, in: repository) != nil
        }
        guard isTaken(base) else { return base }
        return (2...).lazy.map { "\(base)-\($0)" }.first { !isTaken($0) } ?? base
    }

    /// Drafts and Sessions choose the model and permission mode. How the CLI is launched always follows the settings,
    /// so that correcting the path there also fixes existing ones.
    private func withCurrentSetup(_ profile: CLIProfile) -> CLIProfile {
        guard profile.id == settings.cliProfile.id else { return profile }
        var current = settings.cliProfile
        current.model = profile.model
        current.permissionMode = profile.permissionMode
        return current
    }

    private func update(_ id: WorkItemID, _ change: (inout SessionDraft) -> Void) {
        guard var draft = drafts[id] else { return }
        change(&draft)
        drafts[id] = draft
        saveDrafts()
    }

    private func generatedPrompt(for draft: SessionDraft) -> String {
        let templates = settings.templates(for: settings.language)
        guard let template = templates.first(where: { $0.id == draft.preset }) ?? DefaultPromptTemplates
            .templates(for: settings.language).first(where: { $0.id == draft.preset }) else { return draft.prompt }
        return settings.renderPrompt(template, input: draft.input, repository: draft.itemID.repository)
    }

    private func regeneratePrompt(_ id: WorkItemID) {
        update(id) { $0.prompt = generatedPrompt(for: $0) }
    }

    private func regenerateUntouchedPrompts() {
        for draft in drafts.values where !draft.isPromptEdited {
            drafts[draft.itemID]?.prompt = generatedPrompt(for: draft)
        }
        saveDrafts()
    }

    private func saveDrafts() {
        draftStore.save(drafts.values.sorted { ($0.itemID.repository, $0.itemID.number) < ($1.itemID.repository, $1.itemID.number) })
    }
}
