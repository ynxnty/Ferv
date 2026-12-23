import Domain
import Foundation
import Persistence
import Testing

@Test func savedWorktreesRoundTrip() {
    let suite = "ferv.worktree-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let worktree = SavedWorktree(
        itemID: WorkItemID(repository: "acme/web", number: 4), path: "/tmp/web/.worktrees/issue-4", branch: "feat/issue-4",
        createdAt: Date(timeIntervalSince1970: 100)
    )

    UserDefaultsWorktreeStore(defaults: defaults).save([worktree])

    #expect(UserDefaultsWorktreeStore(defaults: defaults).load() == [worktree])
}
