import Foundation

/// A worktree Ferv created for an issue or pull request.
public struct SavedWorktree: Codable, Equatable, Sendable, Identifiable {
    public let itemID: WorkItemID
    public let path: String
    public var branch: String
    public let createdAt: Date

    public init(itemID: WorkItemID, path: String, branch: String, createdAt: Date) {
        self.itemID = itemID
        self.path = path
        self.branch = branch
        self.createdAt = createdAt
    }

    public var id: String { path }
}

/// Stores and restores the worktrees Ferv created.
public protocol WorktreeStore {
    func load() -> [SavedWorktree]
    func save(_ worktrees: [SavedWorktree])
}
