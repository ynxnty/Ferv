/// A Session that is being prepared and has not run yet.
public struct SessionDraft: Codable, Equatable, Sendable, Identifiable {
    public let itemID: WorkItemID
    public let kind: WorkItemKind
    public var profile: CLIProfile
    /// The saved worktree to run in. Nil creates a new one with `branch`.
    public var reusedWorktreePath: String?
    public var branch: String
    public var preset: PresetID
    public var prompt: String
    /// Edited prompts are never regenerated on their own.
    public var isPromptEdited: Bool
    /// What the prompt is generated from, so that it can be regenerated without the item's details.
    public var input: PromptInput

    public init(
        itemID: WorkItemID,
        kind: WorkItemKind,
        profile: CLIProfile,
        reusedWorktreePath: String? = nil,
        branch: String,
        preset: PresetID,
        prompt: String = "",
        isPromptEdited: Bool = false,
        input: PromptInput
    ) {
        self.itemID = itemID
        self.kind = kind
        self.profile = profile
        self.reusedWorktreePath = reusedWorktreePath
        self.branch = branch
        self.preset = preset
        self.prompt = prompt
        self.isPromptEdited = isPromptEdited
        self.input = input
    }

    public var id: WorkItemID { itemID }
}

/// Stores and restores Session drafts.
public protocol SessionDraftStore {
    func load() -> [SessionDraft]
    func save(_ drafts: [SessionDraft])
}

public extension WorkItemKind {
    /// The kind of prompt templates that apply.
    var workType: WorkType { self == .issue ? .issue : .pr }
}

public extension PromptInput {
    init(item: WorkItemDetail, branch: String) {
        let checks = item.checks.filter { $0.status == .failed }.map(\.name)
        self.init(
            id: item.id.number,
            title: item.title,
            description: item.body,
            branch: branch,
            targetBranch: item.targetBranch ?? "",
            ciSummary: checks.isEmpty ? item.ciStatus.rawValue : "failed (\(checks.joined(separator: ", ")))",
            latestReview: Self.openFeedback(on: item)
        )
    }

    /// The comments written since the last commit, or the latest one if all are older.
    private static func openFeedback(on item: WorkItemDetail) -> String {
        let comments = item.comments.filter { $0.author != item.author }
        let lastCommit = item.commits.map(\.date).max() ?? .distantPast
        let recent = comments.filter { $0.createdAt > lastCommit }
        return (recent.isEmpty ? Array(comments.suffix(1)) : recent)
            .map { comment in (comment.location.map { "[\($0)] " } ?? "") + comment.body }
            .joined(separator: "\n\n")
    }
}
