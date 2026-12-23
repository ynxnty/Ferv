/// Whether a prompt template is for an issue or a pull request.
public enum WorkType: String, CaseIterable, Codable, Sendable, Identifiable {
    case pr
    case issue

    public var id: String { rawValue }

    /// English source string, translated by the UI.
    public var label: String {
        switch self {
        case .pr: return "pr"
        case .issue: return "issue"
        }
    }
}

/// The built-in prompt presets.
public enum PresetID: String, CaseIterable, Codable, Sendable, Identifiable {
    case issueImplement = "issue_implement"
    case issueCustom = "issue_custom"
    case prReview = "pr_review"
    case prCI = "pr_ci"
    case prRebase = "pr_rebase"
    case prCustom = "pr_custom"

    public var id: String { rawValue }
}

/// A prompt preset's label and body for one display language.
public struct PromptTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: PresetID
    public var target: WorkType
    public var label: String
    public var body: String

    public init(id: PresetID, target: WorkType, label: String, body: String) {
        self.id = id
        self.target = target
        self.label = label
        self.body = body
    }
}

/// The values substituted into a prompt template.
public struct PromptInput: Codable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let description: String
    public var branch: String
    public let targetBranch: String
    public let ciSummary: String
    public let latestReview: String

    public init(
        id: Int,
        title: String,
        description: String,
        branch: String,
        targetBranch: String,
        ciSummary: String,
        latestReview: String
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.branch = branch
        self.targetBranch = targetBranch
        self.ciSummary = ciSummary
        self.latestReview = latestReview
    }
}
