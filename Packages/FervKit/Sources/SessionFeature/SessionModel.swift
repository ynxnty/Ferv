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

    public init(
        settings: Settings, worktrees: WorktreeModel, git: any GitWorktrees, agent: any AgentRunner,
        draftStore: any SessionDraftStore
    ) {
        self.settings = settings
        self.worktrees = worktrees
        self.git = git
        self.agent = agent
        self.draftStore = draftStore
        drafts = Dictionary(draftStore.load().map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        regenerateUntouchedPrompts()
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

    /// Opens the draft of an item. An existing draft is kept as it is, apart from an explicitly chosen profile.
    public func openDraft(for item: WorkItemDetail, in repository: Repository, profile: CLIProfile? = nil) async {
        guard item.state.isOpen else { return }
        if drafts[item.id] != nil {
            if let profile { update(item.id) { $0.profile = profile } }
            await refreshBranches(in: repository)
            return
        }
        await refreshBranches(in: repository)
        guard drafts[item.id] == nil else { return }

        let saved = worktrees.saved(for: item.id).first
        let branch = saved?.branch ?? unusedBranch(for: item.id, in: repository)
        let preset = PresetID.issueImplement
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

    public func setBranch(_ branch: String, for id: WorkItemID) {
        update(id) { draft in
            guard draft.branch != branch else { return }
            if draft.isPromptEdited, !branch.isEmpty {
                // Only the quoted form is certain to mean the branch.
                draft.prompt = draft.prompt.replacingOccurrences(of: "`\(draft.input.branch)`", with: "`\(branch)`")
            }
            draft.branch = branch
            if !branch.isEmpty { draft.input.branch = branch }
        }
        if drafts[id]?.isPromptEdited == false { regeneratePrompt(id) }
    }

    /// Chooses between a saved worktree and a new branch.
    public func reuseWorktree(_ worktree: SavedWorktree?, for id: WorkItemID, in repository: Repository) {
        guard drafts[id] != nil, drafts[id]?.reusedWorktreePath != worktree?.path else { return }
        update(id) { $0.reusedWorktreePath = worktree?.path }
        setBranch(worktree?.branch ?? unusedBranch(for: id, in: repository), for: id)
    }

    public func templates(for draft: SessionDraft) -> [PromptTemplate] {
        settings.templates(for: settings.language).filter { $0.target == draft.kind.workType }
    }

    public func runBlocker(for draft: SessionDraft, in repository: Repository) -> RunBlocker? {
        if draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyPrompt }
        if draft.reusedWorktreePath != nil { return nil }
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

    /// Follows worktrees that were removed while a draft was going to reuse them.
    public func dropMissingWorktrees(in repository: Repository) {
        let paths = Set(worktrees.worktrees.map(\.path))
        for draft in drafts.values where draft.itemID.repository.lowercased() == repository.id {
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

    public func isInUse(_ worktree: SavedWorktree) -> Bool {
        launching.contains(worktree.itemID) || sessions.values.contains { $0.isLive && $0.worktree.path == worktree.path }
    }

    /// Prepares the worktree and launches the CLI. The draft stays if anything fails.
    public func run(_ id: WorkItemID, in repository: Repository) async {
        await refreshBranches(in: repository)
        guard let draft = drafts[id], runBlocker(for: draft, in: repository) == nil,
              launching.insert(id).inserted else { return }
        defer { launching.remove(id) }
        launchFailures[id] = nil
        do {
            guard let executable = await agent.locateExecutable(preferredPath: draft.profile.binary) else {
                launchFailures[id] = translate("{{name}} was not found. Check its path in Settings.", ["name": draft.profile.name])
                return
            }
            let worktree = try await worktree(for: draft, in: repository)
            // One item has one running Session. The old one must be gone before the new one uses the worktree.
            await sessions[id]?.end()

            let process = try agent.start(AgentLaunch(
                profile: draft.profile, executablePath: executable, prompt: draft.prompt, directory: worktree.path,
                size: TerminalSize(columns: 110, rows: 40)
            ))
            sessions[id] = LiveSession(
                itemID: id, kind: draft.kind, profile: draft.profile, worktree: worktree, startedAt: Date(),
                process: process, agent: agent
            )
            drafts[id] = nil
            saveDrafts()
        } catch {
            launchFailures[id] = worktrees.message(for: error)
        }
    }

    private func worktree(for draft: SessionDraft, in repository: Repository) async throws -> SavedWorktree {
        if let path = draft.reusedWorktreePath {
            await worktrees.reconcile(with: [repository])
            if let saved = worktrees.saved(for: draft.itemID).first(where: { $0.path == path }) { return saved }
            dropMissingWorktrees(in: repository)
            throw GitError.failed(translate("The saved worktree no longer exists. Check the new branch and run again."))
        }
        let created = try await worktrees.create(
            for: draft.itemID, named: "issue-\(draft.itemID.number)",
            branch: draft.branch.trimmingCharacters(in: .whitespaces), in: repository
        )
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
