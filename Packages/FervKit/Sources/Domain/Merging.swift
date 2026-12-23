public enum MergeMethod: String, Codable, CaseIterable, Sendable, Identifiable {
    case merge
    case squash
    case rebase

    public var id: String { rawValue }
}

/// Why GitHub does not allow a pull request to be merged right now.
public enum MergeBlocker: Equatable, Sendable {
    case conflicts
    case draft
    /// The branch rules require it to contain the latest commits of the target branch.
    case behind
    case reviewRequired
    case changesRequested
    /// Another branch rule, such as a required check.
    case rules
}

public struct MergeOptions: Equatable, Sendable {
    /// The methods the repository allows.
    public let methods: [MergeMethod]
    public let blocker: MergeBlocker?

    public init(methods: [MergeMethod], blocker: MergeBlocker? = nil) {
        self.methods = methods
        self.blocker = blocker
    }
}

/// Merges, closes, and reopens items on GitHub.
public protocol GitHubClosing: Sendable {
    func mergeOptions(for id: WorkItemID) async throws -> MergeOptions
    /// - Parameter commit: The latest commit the user has seen. Newer commits make the merge fail.
    func merge(_ id: WorkItemID, method: MergeMethod, commit: String?) async throws
    func setOpen(_ isOpen: Bool, _ id: WorkItemID) async throws
}

/// Remembers the merge method chosen last in each repository.
public protocol MergeMethodStore {
    func method(for repository: String) -> MergeMethod?
    func save(_ method: MergeMethod, for repository: String)
}

/// What exists on this Mac for an item, and is affected when the item is merged or closed.
public struct LocalWork: Equatable, Sendable {
    public var hasDraft: Bool
    /// The state of the Session, if its CLI is running.
    public var liveSession: SessionStatus?
    public var worktree: SavedWorktree?

    public init(hasDraft: Bool = false, liveSession: SessionStatus? = nil, worktree: SavedWorktree? = nil) {
        self.hasDraft = hasDraft
        self.liveSession = liveSession
        self.worktree = worktree
    }
}
