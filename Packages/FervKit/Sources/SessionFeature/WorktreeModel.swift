import Domain
import Foundation
import Observation

/// Creates, remembers, and removes the worktrees Sessions run in.
@MainActor
@Observable
public final class WorktreeModel {
    /// A removal that waits for confirmation because work would be lost.
    public struct PendingRemoval: Identifiable, Equatable {
        public let worktree: SavedWorktree
        public let repository: Repository
        public let unsavedWork: UnsavedWork

        public init(worktree: SavedWorktree, repository: Repository, unsavedWork: UnsavedWork) {
            self.worktree = worktree
            self.repository = repository
            self.unsavedWork = unsavedWork
        }

        public var id: String { worktree.id }
    }

    public var language: Language
    public private(set) var worktrees: [SavedWorktree]
    public var pendingRemoval: PendingRemoval?
    /// Why the last removal failed, by worktree path.
    public private(set) var removalFailures: [String: String] = [:]
    private var removing: Set<String> = []
    /// Whether a Session uses the worktree. Set by `SessionModel`.
    var isInUse: (SavedWorktree) -> Bool = { _ in false }

    private let git: any GitWorktrees
    private let store: any WorktreeStore
    private let now: @Sendable () -> Date

    public init(
        git: any GitWorktrees,
        store: any WorktreeStore,
        language: Language = .en,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.git = git
        self.store = store
        self.language = language
        self.now = now
        worktrees = store.load()
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    /// The saved worktrees of an item, newest first.
    public func saved(for item: WorkItemID) -> [SavedWorktree] {
        worktrees.filter { $0.itemID == item }.sorted { $0.createdAt > $1.createdAt }
    }

    /// The saved worktree that already uses a branch name in the same repository.
    public func worktree(usingBranch branch: String, in repository: Repository) -> SavedWorktree? {
        let branch = branch.trimmingCharacters(in: .whitespaces)
        return worktrees.first { $0.branch == branch && $0.itemID.belongs(to: repository) }
    }

    public func create(for item: WorkItemID, named name: String, branch: String, in repository: Repository) async throws -> SavedWorktree {
        if worktree(usingBranch: branch, in: repository) != nil { throw GitError.branchExists(branch) }
        let created = try await git.createWorktree(named: name, branch: branch, in: repository)
        let saved = SavedWorktree(itemID: item, path: created.path, branch: created.branch ?? branch, createdAt: now())
        worktrees.append(saved)
        store.save(worktrees)
        return saved
    }

    /// Drops worktrees that were removed outside Ferv and picks up branches that were switched.
    public func reconcile(with repositories: [Repository]) async {
        for repository in repositories {
            let known = Set(worktrees.map(\.path))
            // A repository that cannot be read says nothing about its worktrees.
            guard let actual = try? await git.worktrees(in: repository) else { continue }
            let branches = Dictionary(actual.map { ($0.path, $0.branch) }, uniquingKeysWith: { first, _ in first })
            worktrees = worktrees.compactMap { saved in
                // The repository may have been registered again with another clone, which knows nothing about this folder.
                guard saved.itemID.belongs(to: repository), known.contains(saved.path),
                      saved.path.hasPrefix(repository.localPath + "/") else { return saved }
                guard let branch = branches[saved.path] else { return nil }
                var updated = saved
                updated.branch = branch ?? saved.branch
                return updated
            }
        }
        store.save(worktrees)
    }

    /// Whether the worktree is being removed or waits for the user to confirm that.
    public func isRemoving(_ worktree: SavedWorktree) -> Bool {
        removing.contains(worktree.path) || pendingRemoval?.worktree.path == worktree.path
    }

    /// Removes a worktree right away if nothing would be lost, and asks for confirmation otherwise.
    public func requestRemoval(of worktree: SavedWorktree, in repository: Repository) async {
        await remove(worktree, in: repository, discardingUnsavedWork: false)
    }

    /// Removes the worktree the user has just confirmed.
    public func confirmRemoval() async {
        guard let pending = pendingRemoval else { return }
        // Only what the user has seen may be discarded.
        if let current = try? await git.unsavedWork(inWorktree: pending.worktree.path), current != pending.unsavedWork {
            pendingRemoval = PendingRemoval(worktree: pending.worktree, repository: pending.repository, unsavedWork: current)
            return
        }
        guard pendingRemoval == pending else { return }
        pendingRemoval = nil
        await remove(pending.worktree, in: pending.repository, discardingUnsavedWork: true)
    }

    private func remove(_ worktree: SavedWorktree, in repository: Repository, discardingUnsavedWork: Bool) async {
        guard !isInUse(worktree), removing.insert(worktree.path).inserted else { return }
        defer { removing.remove(worktree.path) }
        removalFailures[worktree.path] = nil
        do {
            try await git.removeWorktree(at: worktree.path, in: repository, discardingUnsavedWork: discardingUnsavedWork)
            worktrees.removeAll { $0.path == worktree.path }
            store.save(worktrees)
        } catch GitError.unsavedWork(let work) {
            pendingRemoval = PendingRemoval(worktree: worktree, repository: repository, unsavedWork: work)
        } catch {
            await reconcile(with: [repository])
            if worktrees.contains(where: { $0.path == worktree.path }) {
                removalFailures[worktree.path] = message(for: error)
            }
        }
    }

    public func message(for error: Error) -> String {
        guard let error = error as? GitError else { return error.localizedDescription }
        switch error {
        case .invalidBranchName(let name):
            return translate("{{branch}} is not a valid branch name.", ["branch": name])
        case .branchExists(let name):
            return translate("The branch {{branch}} already exists.", ["branch": name])
        case .remoteNotFound:
            return translate("No remote of the local clone points to this GitHub repository.")
        case .unsavedWork:
            return translate("The worktree has work that is not saved elsewhere.")
        case .failed(let message):
            return message
        }
    }
}
