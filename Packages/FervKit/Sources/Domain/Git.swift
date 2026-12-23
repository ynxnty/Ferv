/// The result of checking whether a folder is the local clone of a GitHub repository.
public enum GitRepositoryCheck: Equatable, Sendable {
    case valid(root: String)
    case notGitRepository
    case remoteMismatch(remotes: [String])
}

/// A linked worktree that exists on disk.
public struct GitWorktree: Equatable, Sendable {
    public let path: String
    /// Nil while HEAD is detached.
    public let branch: String?

    public init(path: String, branch: String?) {
        self.path = path
        self.branch = branch
    }
}

/// Work that would no longer be easy to find after removing a worktree.
public struct UnsavedWork: Equatable, Sendable {
    /// Paths of changed and untracked files.
    public let uncommittedFiles: [String]
    /// Summaries of commits that are on no remote branch.
    public let unpushedCommits: [String]
    /// Whether HEAD is detached and some of these commits are on no local branch either.
    public let hasCommitsOutsideBranches: Bool

    public init(uncommittedFiles: [String] = [], unpushedCommits: [String] = [], hasCommitsOutsideBranches: Bool = false) {
        self.uncommittedFiles = uncommittedFiles
        self.unpushedCommits = unpushedCommits
        self.hasCommitsOutsideBranches = hasCommitsOutsideBranches
    }

    public var isEmpty: Bool { uncommittedFiles.isEmpty && unpushedCommits.isEmpty }
}

public enum GitError: Error, Equatable, Sendable {
    case invalidBranchName(String)
    case branchExists(String)
    /// The branch is checked out in another folder, and Git allows that only once.
    case branchCheckedOut(branch: String, path: String)
    /// The local branch and the one on GitHub both have commits the other does not.
    case branchDiverged(String)
    /// GitHub has commits that the pushed branch was never based on.
    case remoteHasOtherCommits(String)
    /// No remote of the local clone points to the GitHub repository.
    case remoteNotFound
    case unsavedWork(UnsavedWork)
    /// Git's own message.
    case failed(String)
}

/// The Git boundary. `GitClient` implements it by running `git`.
public protocol Git: Sendable {
    func checkRepository(at path: String, expected: RepositorySlug) async -> GitRepositoryCheck
}

/// Creates and removes the worktrees that Sessions run in.
public protocol GitWorktrees: Sendable {
    /// Creates a worktree with a new branch from the freshly fetched default branch.
    /// It is placed at `.worktrees/<name>`, with a suffix if that folder is taken.
    func createWorktree(named name: String, branch: String, in repository: Repository) async throws -> GitWorktree
    /// Creates a worktree with a branch that exists on GitHub, for example that of a pull request.
    func createWorktree(named name: String, checkingOut branch: String, in repository: Repository) async throws -> GitWorktree
    /// Brings a worktree up to date with its branch on GitHub, if that needs no merge.
    func fastForward(worktree path: String, in repository: Repository) async throws
    /// Lists the linked worktrees whose folder still exists.
    func worktrees(in repository: Repository) async throws -> [GitWorktree]
    /// Names of the local branches.
    func branches(in repository: Repository) async throws -> Set<String>
    func unsavedWork(inWorktree path: String) async throws -> UnsavedWork
    /// Removes a worktree and keeps its branch. Throws `unsavedWork` unless discarding it is allowed.
    func removeWorktree(at path: String, in repository: Repository, discardingUnsavedWork: Bool) async throws
}
