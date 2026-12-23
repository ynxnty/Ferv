import Domain
import Foundation
import SessionFeature
import Testing

final class InMemoryWorktreeStore: WorktreeStore {
    var worktrees: [SavedWorktree]
    init(_ worktrees: [SavedWorktree] = []) { self.worktrees = worktrees }
    func load() -> [SavedWorktree] { worktrees }
    func save(_ worktrees: [SavedWorktree]) { self.worktrees = worktrees }
}

actor FakeWorktrees: GitWorktrees {
    var existing: [GitWorktree] = []
    var unsaved: [String: UnsavedWork] = [:]
    var failure: GitError?
    var branches: Set<String> = ["main"]
    private(set) var discarded: [Bool] = []

    func set(branches: Set<String>) { self.branches = branches }
    func set(existing: [GitWorktree]) { self.existing = existing }
    func set(unsaved: UnsavedWork, at path: String) { self.unsaved[path] = unsaved }
    func set(failure: GitError?) { self.failure = failure }

    func createWorktree(named name: String, branch: String, in repository: Repository) async throws -> GitWorktree {
        if let failure { throw failure }
        let worktree = GitWorktree(path: "\(repository.localPath)/.worktrees/\(name)", branch: branch)
        existing.append(worktree)
        return worktree
    }

    private(set) var fastForwarded: [String] = []

    func createWorktree(named name: String, checkingOut branch: String, in repository: Repository) async throws -> GitWorktree {
        try await createWorktree(named: name, branch: branch, in: repository)
    }

    func fastForward(worktree path: String, in repository: Repository) async throws { fastForwarded.append(path) }

    func worktrees(in repository: Repository) async throws -> [GitWorktree] {
        if let failure { throw failure }
        return existing
    }

    func branches(in repository: Repository) async throws -> Set<String> { branches.union(existing.compactMap(\.branch)) }

    func unsavedWork(inWorktree path: String) async throws -> UnsavedWork { unsaved[path] ?? UnsavedWork() }

    func removeWorktree(at path: String, in repository: Repository, discardingUnsavedWork: Bool) async throws {
        if let failure { throw failure }
        if !discardingUnsavedWork, let work = unsaved[path] { throw GitError.unsavedWork(work) }
        discarded.append(discardingUnsavedWork)
        existing.removeAll { $0.path == path }
    }
}

let web = Repository(fullName: "acme/web", localPath: "/tmp/web")
let item = WorkItemID(repository: "acme/web", number: 4)

@MainActor
@Test func createdWorktreesAreRemembered() async throws {
    let store = InMemoryWorktreeStore()
    let model = WorktreeModel(git: FakeWorktrees(), store: store)

    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)

    #expect(model.saved(for: item) == [saved])
    #expect(model.saved(for: WorkItemID(repository: "acme/api", number: 4)).isEmpty)
    #expect(WorktreeModel(git: FakeWorktrees(), store: store).worktrees == [saved])
}

@MainActor
@Test func aBranchOfASavedWorktreeCannotBeUsedAgain() async throws {
    let model = WorktreeModel(git: FakeWorktrees(), store: InMemoryWorktreeStore(), language: .ja)
    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)

    #expect(model.worktree(usingBranch: " feat/issue-4 ", in: web) == saved)
    #expect(model.worktree(usingBranch: "feat/issue-4", in: Repository(fullName: "acme/api", localPath: "/")) == nil)
    await #expect(throws: GitError.branchExists("feat/issue-4")) {
        _ = try await model.create(for: item, named: "x", branch: "feat/issue-4", in: web)
    }
    #expect(model.message(for: GitError.branchExists("feat/issue-4")) == "ブランチ feat/issue-4 はすでに存在します。")
}

@MainActor
@Test func cleanWorktreesAreRemovedWithoutAsking() async throws {
    let git = FakeWorktrees()
    let model = WorktreeModel(git: git, store: InMemoryWorktreeStore())
    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)

    await model.requestRemoval(of: saved, in: web)

    #expect(model.pendingRemoval == nil)
    #expect(model.worktrees.isEmpty)
    #expect(await git.discarded == [false])
}

@MainActor
@Test func unsavedWorkIsShownBeforeRemoval() async throws {
    let git = FakeWorktrees()
    let model = WorktreeModel(git: git, store: InMemoryWorktreeStore())
    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)
    let work = UnsavedWork(uncommittedFiles: ["a.swift"], unpushedCommits: ["abc Fix"])
    await git.set(unsaved: work, at: saved.path)

    await model.requestRemoval(of: saved, in: web)
    #expect(model.pendingRemoval?.unsavedWork == work)
    #expect(model.worktrees == [saved])
    #expect(await git.discarded.isEmpty)

    await model.confirmRemoval()
    #expect(model.pendingRemoval == nil)
    #expect(model.worktrees.isEmpty)
    #expect(await git.discarded == [true])
}

@MainActor
@Test func savedWorktreesFollowTheRealState() async throws {
    let git = FakeWorktrees()
    let model = WorktreeModel(git: git, store: InMemoryWorktreeStore())
    let kept = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)
    _ = try await model.create(for: item, named: "issue-4b", branch: "gone", in: web)

    await git.set(existing: [GitWorktree(path: kept.path, branch: "renamed")])
    await model.reconcile(with: [web])
    #expect(model.worktrees.map(\.branch) == ["renamed"])

    // An unreadable repository must not make Ferv forget its worktrees.
    await git.set(failure: .failed("disk is not mounted"))
    await model.reconcile(with: [web])
    #expect(model.worktrees.count == 1)

    await model.requestRemoval(of: model.worktrees[0], in: web)
    #expect(model.removalFailures[kept.path] == "disk is not mounted")
}

@MainActor
@Test func onlyWorkTheUserHasSeenIsDiscarded() async throws {
    let git = FakeWorktrees()
    let model = WorktreeModel(git: git, store: InMemoryWorktreeStore())
    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)
    await git.set(unsaved: UnsavedWork(uncommittedFiles: ["a.swift"]), at: saved.path)
    await model.requestRemoval(of: saved, in: web)

    let more = UnsavedWork(uncommittedFiles: ["a.swift", "b.swift"])
    await git.set(unsaved: more, at: saved.path)
    await model.confirmRemoval()
    #expect(await git.discarded.isEmpty)
    #expect(model.pendingRemoval?.unsavedWork == more)

    await model.confirmRemoval()
    #expect(await git.discarded == [true])
}

@MainActor
@Test func registeringAnotherCloneKeepsWorktreesOfTheOldOne() async throws {
    let model = WorktreeModel(git: FakeWorktrees(), store: InMemoryWorktreeStore())
    let saved = try await model.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)

    let other = WorktreeModel(git: FakeWorktrees(), store: InMemoryWorktreeStore(model.worktrees))
    await other.reconcile(with: [Repository(fullName: "acme/web", localPath: "/tmp/another-clone")])
    #expect(other.worktrees == [saved])
}
