import Foundation

enum WorkType: String, CaseIterable, Identifiable {
    case pr, issue
    var id: String { rawValue }
}

enum Language: String, CaseIterable, Identifiable {
    case en, ja
    var id: String { rawValue }
}

enum ItemState: String { case open, merged, closed }

enum KanbanStage: String, CaseIterable, Identifiable {
    case open
    case inReview = "in_review"
    case changesRequested = "changes_requested"
    case ready
    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: return "Open / Triage"
        case .inReview: return "In Review"
        case .changesRequested: return "Changes Requested"
        case .ready: return "Ready to Merge"
        }
    }
}

enum CIStatus: String { case passed, failed, running, none }

enum SessionStatus: String { case draft, running, waiting, idle, stopped }

enum DetailTab: String { case overview, session, commits, files }

enum PresetId: String {
    case issueImplement = "issue_implement"
    case issueCustom = "issue_custom"
    case prReview = "pr_review"
    case prCI = "pr_ci"
    case prRebase = "pr_rebase"
    case prCustom = "pr_custom"
}

enum StateFilter { case open, closedMerged, all }

enum ViewMode: String { case split, board }

struct Repo: Identifiable, Hashable {
    var id: String
    var name: String
    var fullName: String
    var defaultBranch: String
    var localPath: String
}

struct Comment: Identifiable, Hashable {
    var id: String
    var author: String
    var initials: String
    var role: String?
    var body: String
    var createdAt: String
}

struct Commit: Hashable {
    var sha: String
    var message: String
    var author: String
    var time: String
}

struct DiffLine: Hashable {
    enum Kind { case context, add, del }
    var type: Kind
    var oldNum: Int?
    var newNum: Int?
    var content: String
}

struct DiffFile: Hashable {
    var path: String
    var additions: Int
    var deletions: Int
    var lines: [DiffLine]
}

struct TerminalLine: Identifiable, Hashable {
    enum Kind { case cmd, info, success, warn, error, diffAdd, diffDel, prompt, dim, accent }
    var id = UUID()
    var kind: Kind
    var text: String
}

enum DevinPermissionMode: String, CaseIterable, Identifiable {
    case normal
    case acceptEdits = "accept-edits"
    case smart
    case autonomous
    case dangerous
    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: return "Normal — ask before actions"
        case .acceptEdits: return "Accept edits"
        case .smart: return "Smart"
        case .autonomous: return "Autonomous"
        case .dangerous: return "Dangerous"
        }
    }
}

struct AgentProfile: Identifiable, Hashable {
    var id: String
    var name: String
    var binary: String
    var model: String
    var badge: String?
    var argsTemplate: String
    var permissionMode: DevinPermissionMode
    var enabled: Bool
}

struct PromptTemplate: Identifiable, Hashable {
    var id: PresetId
    var target: WorkType
    var label: String
    var body: String
}

struct SavedWorktree: Hashable {
    var itemId: Int
    var repoId: String
    var path: String
    var branch: String
    var lastProfileId: String
}

final class SessionBox { let value: AgentSession; init(_ v: AgentSession) { value = v } }

struct AgentSession: Identifiable {
    var id: String
    var itemId: Int
    var repoId: String
    var profileId: String
    var worktreePath: String
    var branch: String
    var isExistingBranch: Bool
    var reuseExistingWorktree: Bool
    var presetId: PresetId
    var draftPrompt: String
    var status: SessionStatus
    var lines: [TerminalLine]
    /// Session that was live before re-assigning; restored when the draft is cancelled.
    var previousSession: SessionBox?
}

struct Reviewer: Hashable {
    enum Status { case approved, changesRequested, pending }
    var name: String
    var initials: String
    var status: Status
}

struct Person: Hashable {
    var name: String
    var initials: String
}

struct ChecklistItem: Hashable {
    var text: String
    var done: Bool
}

struct WorkItem: Identifiable {
    var id: Int
    var type: WorkType
    var repoId: String
    var title: String
    var description: String
    var state: ItemState
    var stage: KanbanStage
    var author: String
    var authorInitials: String
    var createdAt: String
    var updatedAt: String
    var sourceBranch: String?
    var targetBranch: String?
    var labels: [String]
    var ciStatus: CIStatus
    var ciSummary: String?
    var reviewers: [Reviewer]
    var assignees: [Person]
    var milestone: String?
    var linkedIssues: [String]?
    var checklist: [ChecklistItem]?
    var comments: [Comment]
    var commits: [Commit]
    var files: [DiffFile]
}

struct PendingClose: Identifiable {
    var itemId: Int
    var nextState: ItemState
    var id: Int { itemId }
}
