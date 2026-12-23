import SwiftUI
import Observation

/// Single source of UI state, ported from the React mock's `App` component.
/// Everything here is in-memory mock behaviour; real Git / Devin integration replaces the handlers later.
@MainActor
@Observable
final class AppStore {
    // Appearance & language
    var darkMode = false
    private(set) var language: Language = .en
    var viewMode: ViewMode = .split

    // Data
    var repos: [Repo] = MockData.repos
    var items: [WorkItem] = MockData.items
    var profiles: [AgentProfile] = MockData.defaultProfiles
    var templatesByLanguage: [Language: [PromptTemplate]] = MockData.templatesByLanguage
    var sessions: [Int: AgentSession] = [:]
    var savedWorktrees: [Int: SavedWorktree] = [:]

    // Navigation / filters
    var activeRepo = "web-app"
    var activeWorkType: WorkType = .issue
    var stateFilter: StateFilter = .open
    var listQuery = ""
    var boardQuery = ""
    var boardLabelFilter: String?
    var selectedItemId: Int? = 405
    var detailTab: DetailTab = .overview
    var sheetItemId: Int?

    // Modals
    var cmdOpen = false
    var settingsOpen = false
    var registerRepoOpen = false
    var newItemOpen = false
    var pendingClose: PendingClose?

    // MARK: - i18n

    func t(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    var templates: [PromptTemplate] { templatesByLanguage[language] ?? [] }

    func setLanguage(_ next: Language) {
        guard next != language else { return }
        language = next
        // Regenerate untouched draft prompts in the new language (mirrors the mock's effect).
        for (id, session) in sessions where session.status == .draft {
            guard let item = item(id),
                  let tpl = templates.first(where: { $0.id == session.presetId }) else { continue }
            sessions[id]?.draftPrompt = Formatting.renderPromptTemplate(tpl.body, item: item, branch: session.branch, language: language)
        }
    }

    // MARK: - Derived

    var defaultProfile: AgentProfile {
        profiles.first(where: { $0.enabled }) ?? profiles.first ?? MockData.defaultProfiles[0]
    }

    func profile(_ id: String) -> AgentProfile {
        profiles.first(where: { $0.id == id }) ?? defaultProfile
    }

    func item(_ id: Int) -> WorkItem? { items.first(where: { $0.id == id }) }

    func repo(_ id: String) -> Repo { repos.first(where: { $0.id == id }) ?? repos[0] }

    private func matches(_ item: WorkItem, query: String, includeAuthor: Bool) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return item.title.lowercased().contains(q)
            || "#\(item.id)".contains(q)
            || (includeAuthor && item.author.lowercased().contains(q))
            || item.labels.contains(where: { $0.lowercased().contains(q) })
    }

    var filteredListItems: [WorkItem] {
        items.filter { item in
            guard item.repoId == activeRepo, item.type == activeWorkType else { return false }
            switch stateFilter {
            case .open where item.state != .open: return false
            case .closedMerged where item.state == .open: return false
            default: break
            }
            return matches(item, query: listQuery, includeAuthor: true)
        }
    }

    var filteredBoardItems: [WorkItem] {
        items.filter { item in
            guard item.repoId == activeRepo, item.type == activeWorkType, item.state == .open else { return false }
            if let label = boardLabelFilter, !item.labels.contains(label) { return false }
            return matches(item, query: boardQuery, includeAuthor: false)
        }
    }

    var selectedItem: WorkItem? {
        if let id = selectedItemId, let found = item(id),
           found.repoId == activeRepo, found.type == activeWorkType {
            switch stateFilter {
            case .open where found.state == .open: return found
            case .closedMerged where found.state != .open: return found
            case .all: return found
            default: break
            }
        }
        return filteredListItems.first
    }

    func openCount(repo: String) -> Int {
        items.filter { $0.repoId == repo && $0.state == .open }.count
    }

    func openCount(type: WorkType) -> Int {
        items.filter { $0.repoId == activeRepo && $0.type == type && $0.state == .open }.count
    }

    var activeSessions: [AgentSession] {
        sessions.values.filter { $0.status != .stopped }.sorted { $0.itemId > $1.itemId }
    }

    // MARK: - Item mutations

    private func mutate(_ id: Int, _ change: (inout WorkItem) -> Void) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[idx])
    }

    func updateStage(_ id: Int, _ stage: KanbanStage) {
        mutate(id) { $0.stage = stage; $0.updatedAt = t("just now") }
    }

    func updateState(_ id: Int, _ state: ItemState) {
        if state == .closed || state == .merged {
            pendingClose = PendingClose(itemId: id, nextState: state)
            return
        }
        mutate(id) { $0.state = state; $0.updatedAt = t("just now") }
    }

    func confirmClose(removeWorktree: Bool) {
        guard let pending = pendingClose else { return }
        let itemId = pending.itemId
        let active = sessions[itemId]
        mutate(itemId) { $0.state = pending.nextState; $0.updatedAt = t("just now") }
        sessions[itemId] = nil
        if removeWorktree {
            savedWorktrees[itemId] = nil
        } else if let active, active.status != .draft {
            savedWorktrees[itemId] = SavedWorktree(
                itemId: itemId, repoId: active.repoId, path: active.worktreePath,
                branch: active.branch, lastProfileId: active.profileId)
        }
        pendingClose = nil
    }

    func addComment(_ id: Int, _ body: String) {
        let comment = Comment(id: "c-\(UUID().uuidString.prefix(6))", author: "alexrivera", initials: "AR",
                              role: "You", body: body, createdAt: t("just now"))
        mutate(id) { $0.comments.append(comment); $0.updatedAt = t("just now") }
    }

    func toggleChecklist(_ id: Int, _ idx: Int) {
        mutate(id) { item in
            guard var list = item.checklist, list.indices.contains(idx) else { return }
            list[idx].done.toggle()
            item.checklist = list
        }
    }

    // MARK: - Draft composer & session lifecycle

    func openDraft(_ itemId: Int, profileId: String? = nil) {
        guard let target = item(itemId), target.state == .open else { return }
        let repo = repo(target.repoId)
        let existing = sessions[itemId]
        let savedWt = savedWorktrees[itemId]
        let live = existing.flatMap { $0.status != .draft ? $0 : nil }
        let reuseSaved = live == nil && savedWt != nil

        let chosenProfile = profileId ?? live?.profileId ?? (reuseSaved ? savedWt?.lastProfileId : nil) ?? defaultProfile.id
        let prefix = target.type == .pr ? "pr-\(itemId)" : "issue-\(itemId)"
        let isExistingBranch = live?.isExistingBranch ?? (reuseSaved ? true : (target.type == .pr && target.sourceBranch != nil))
        let reuseExisting = live?.reuseExistingWorktree ?? reuseSaved
        let branch = live?.branch ?? (reuseSaved ? savedWt!.branch : (isExistingBranch ? (target.sourceBranch ?? "pr/\(itemId)") : "feat/\(prefix)"))
        let worktreePath = live?.worktreePath ?? (reuseSaved ? savedWt!.path : "\(repo.localPath)/.worktrees/\(prefix)")

        let presetId = Formatting.defaultPresetId(for: target)
        let tpl = templates.first(where: { $0.id == presetId }) ?? templates[0]
        let prompt = Formatting.renderPromptTemplate(tpl.body, item: target, branch: branch, language: language)

        var previous: SessionBox? = existing?.previousSession
        if var live {
            live.previousSession = nil
            previous = SessionBox(live)
        }

        sessions[itemId] = AgentSession(
            id: existing?.id ?? "sess_\(UUID().uuidString.prefix(6).lowercased())",
            itemId: itemId, repoId: target.repoId, profileId: chosenProfile,
            worktreePath: worktreePath, branch: branch, isExistingBranch: isExistingBranch,
            reuseExistingWorktree: reuseExisting, presetId: presetId, draftPrompt: prompt,
            status: .draft, lines: existing?.lines ?? [], previousSession: previous)
        detailTab = .session
    }

    func updateDraft(_ itemId: Int, profileId: String? = nil, branch: String? = nil, prompt: String? = nil) {
        guard sessions[itemId] != nil else { return }
        if let profileId { sessions[itemId]?.profileId = profileId }
        if let branch { sessions[itemId]?.branch = branch }
        if let prompt { sessions[itemId]?.draftPrompt = prompt }
    }

    func toggleWorktreeMode(_ itemId: Int, reuse: Bool) {
        guard var cur = sessions[itemId], let target = item(itemId) else { return }
        let savedWt = savedWorktrees[itemId]
        let repo = repo(target.repoId)
        if reuse, let savedWt {
            if !cur.branch.isEmpty { cur.draftPrompt = cur.draftPrompt.replacingOccurrences(of: cur.branch, with: savedWt.branch) }
            cur.reuseExistingWorktree = true
            cur.isExistingBranch = true
            cur.branch = savedWt.branch
            cur.worktreePath = savedWt.path
        } else {
            let prefix = "issue-\(itemId)"
            let base = "feat/\(prefix)"
            let collides = savedWt?.branch == base
            let nextBranch = collides ? "\(base)-v2" : base
            if !cur.branch.isEmpty { cur.draftPrompt = cur.draftPrompt.replacingOccurrences(of: cur.branch, with: nextBranch) }
            cur.reuseExistingWorktree = false
            cur.isExistingBranch = false
            cur.branch = nextBranch
            cur.worktreePath = "\(repo.localPath)/.worktrees/\(collides ? "\(prefix)-v2" : prefix)"
        }
        sessions[itemId] = cur
    }

    func selectPreset(_ itemId: Int, _ presetId: PresetId) {
        guard let target = item(itemId), let tpl = templates.first(where: { $0.id == presetId }),
              let cur = sessions[itemId] else { return }
        sessions[itemId]?.presetId = presetId
        sessions[itemId]?.draftPrompt = Formatting.renderPromptTemplate(tpl.body, item: target, branch: cur.branch, language: language)
    }

    func branchCollides(_ itemId: Int) -> Bool {
        guard let s = sessions[itemId], let target = item(itemId), let saved = savedWorktrees[itemId] else { return false }
        return target.type == .issue && !s.reuseExistingWorktree && s.branch.trimmingCharacters(in: .whitespaces) == saved.branch
    }

    func runDraft(_ itemId: Int) {
        guard var cur = sessions[itemId], !cur.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !branchCollides(itemId) else { return }
        let prof = profile(cur.profileId)
        let promptFile = "/tmp/prompt-\(itemId).md"
        let worktreeLog: String
        if cur.reuseExistingWorktree {
            worktreeLog = "[session] " + t("Reusing existing worktree {{path}} (branch {{branch}})", ["path": cur.worktreePath, "branch": cur.branch])
        } else if cur.isExistingBranch {
            worktreeLog = "[session] git fetch origin \(cur.branch) && git worktree add \(cur.worktreePath) \(cur.branch)"
        } else {
            worktreeLog = "[session] git worktree add \(cur.worktreePath) -b \(cur.branch)"
        }
        let preview = cur.draftPrompt.split(separator: "\n", omittingEmptySubsequences: false).prefix(6).joined(separator: "\n")
        let badge = prof.badge.map { " (\(t($0)))" } ?? ""
        cur.lines = [
            TerminalLine(kind: .dim, text: worktreeLog),
            TerminalLine(kind: .dim, text: "[session] " + t("wrote {{file}} ({{count}} chars)", ["file": promptFile, "count": cur.draftPrompt.count])),
            TerminalLine(kind: .cmd, text: "❯ " + Formatting.buildCliCommand(prof, promptFile: promptFile)),
            TerminalLine(kind: .info, text: "\(prof.name) (darwin-arm64) · model=\(prof.model)\(badge)"),
            TerminalLine(kind: .dim, text: t("--- Prompt ---")),
            TerminalLine(kind: .dim, text: preview),
            TerminalLine(kind: .accent, text: t("● Inspecting {{path}} on branch {{branch}}...", ["path": cur.worktreePath, "branch": cur.branch])),
        ]
        cur.status = .running
        cur.previousSession = nil
        sessions[itemId] = cur
        if cur.reuseExistingWorktree { savedWorktrees[itemId] = nil }

        after(0.65) { [weak self] in
            guard let self, self.sessions[itemId]?.status == .running else { return }
            self.sessions[itemId]?.status = .idle
            self.sessions[itemId]?.lines.append(TerminalLine(kind: .success, text: self.t("✓ Baseline `ael check` passed (0 violations). Ready for interactive commands.")))
        }
    }

    func discardDraft(_ itemId: Int) {
        guard let cur = sessions[itemId] else { return }
        sessions[itemId] = cur.previousSession?.value
    }

    func sendStdin(_ itemId: Int, _ raw: String) {
        let cmd = raw.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty, sessions[itemId] != nil else { return }
        if cmd == "clear" { sessions[itemId]?.lines = []; return }
        sessions[itemId]?.status = .running
        sessions[itemId]?.lines.append(TerminalLine(kind: .cmd, text: "❯ \(cmd)"))

        after(0.42) { [weak self] in
            guard let self, let cur = self.sessions[itemId] else { return }
            let prof = self.profile(cur.profileId)
            var out: [TerminalLine] = []
            switch cmd.lowercased() {
            case "ael check":
                out = [TerminalLine(kind: .dim, text: self.t("Running architecture rule verification...")),
                       TerminalLine(kind: .success, text: self.t("✓ ael check: 14/14 rules passed (0 violations)"))]
            case "git status":
                out = [TerminalLine(kind: .info, text: self.t("On branch {{branch}}", ["branch": cur.branch])),
                       TerminalLine(kind: .diffAdd, text: "  modified:   src/lib/auth/session-manager.ts")]
            case "git diff":
                out = [TerminalLine(kind: .diffDel, text: "-  this.refreshTimer = window.setInterval(() => this.refresh(), 600_000);"),
                       TerminalLine(kind: .diffAdd, text: "+  document.addEventListener(\"visibilitychange\", this.handleVisibility);")]
            case "y", "yes":
                out = [TerminalLine(kind: .info, text: self.t("● Confirmed. Running test suite...")),
                       TerminalLine(kind: .success, text: self.t("✓ All tests passed (12/12)."))]
            case "n", "no":
                out = [TerminalLine(kind: .warn, text: self.t("Command skipped. Waiting for next instruction."))]
            default:
                out = [TerminalLine(kind: .accent, text: self.t("● [{{profile}} · {{model}}] Executing in {{path}}...", ["profile": prof.name, "model": prof.model, "path": cur.worktreePath])),
                       TerminalLine(kind: .success, text: self.t("✓ Applied changes and verified with `ael check`."))]
            }
            self.sessions[itemId]?.status = .idle
            self.sessions[itemId]?.lines.append(contentsOf: out)
        }
    }

    func removeWorktree(_ itemId: Int) {
        let active = sessions[itemId]
        sessions[itemId] = nil
        if let active, savedWorktrees[itemId]?.path == active.worktreePath { savedWorktrees[itemId] = nil }
    }

    func removeSavedWorktree(_ itemId: Int) { savedWorktrees[itemId] = nil }

    // MARK: - Navigation

    func reveal(itemId: Int, tab: DetailTab? = nil) {
        if let target = item(itemId) {
            activeRepo = target.repoId
            activeWorkType = target.type
            if target.state != .open && stateFilter == .open { stateFilter = .all }
        }
        if let tab { detailTab = tab }
        if viewMode == .split { selectedItemId = itemId } else { sheetItemId = itemId }
    }

    func registerRepo(input: String, localPath: String) {
        var cleaned = input.trimmingCharacters(in: .whitespaces)
        if let range = cleaned.range(of: #"^https?://github\.com/"#, options: .regularExpression) { cleaned.removeSubrange(range) }
        if cleaned.hasSuffix(".git") { cleaned.removeLast(4) }
        guard !cleaned.isEmpty else { return }
        let parts = cleaned.split(separator: "/").map(String.init)
        let name = parts.last ?? cleaned
        let fullName = parts.count > 1 ? cleaned : "acme-corp/\(name)"
        let id = name.lowercased().replacingOccurrences(of: #"[^a-z0-9-]"#, with: "-", options: .regularExpression)
        let path = localPath.trimmingCharacters(in: .whitespaces).isEmpty ? "~/dev/\(name)" : localPath
        if !repos.contains(where: { $0.id == id }) {
            repos.append(Repo(id: id, name: name, fullName: fullName, defaultBranch: "main", localPath: path))
        }
        activeRepo = id
    }

    func createItem(repoId: String, title: String, description: String) {
        let type = activeWorkType
        let nextId = (items.map(\.id).max() ?? 0) + 1
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        items.insert(WorkItem(
            id: nextId, type: type, repoId: repoId, title: title,
            description: desc.isEmpty ? "No description provided." : desc,
            state: .open, stage: .open, author: "alexrivera", authorInitials: "AR",
            createdAt: t("just now"), updatedAt: t("just now"),
            sourceBranch: type == .pr ? "feat/item-\(nextId)" : nil,
            targetBranch: type == .pr ? "main" : nil,
            labels: ["triage"], ciStatus: type == .pr ? .running : .none,
            ciSummary: type == .pr ? "1/3 checks running" : nil,
            reviewers: [], assignees: [Person(name: "alexrivera", initials: "AR")],
            comments: [], commits: [], files: []), at: 0)
        activeRepo = repoId
        stateFilter = .open
        selectedItemId = nextId
        detailTab = .overview
    }

    private func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            withAnimation(.easeOut(duration: 0.2)) { work() }
        }
    }
}
