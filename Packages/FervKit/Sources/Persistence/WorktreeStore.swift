import Domain
import Foundation

/// Persists the worktrees Ferv created as JSON in `UserDefaults`.
public struct UserDefaultsWorktreeStore: WorktreeStore {
    private let storage: UserDefaultsJSONStore<[SavedWorktree]>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.worktrees") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> [SavedWorktree] {
        storage.load(fallback: [])
    }

    public func save(_ worktrees: [SavedWorktree]) {
        storage.save(worktrees)
    }
}
