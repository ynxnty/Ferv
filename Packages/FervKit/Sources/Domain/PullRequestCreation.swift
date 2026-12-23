/// What a branch adds to the branch it will be merged into.
public struct BranchChanges: Equatable, Sendable {
    public let branch: String
    /// The commit that was compared. Pushing it publishes exactly these changes.
    public let head: String
    /// Newest first.
    public let commits: [WorkItemCommit]
    public let files: [WorkItemFileDiff]
    /// Changed and untracked files that no commit contains.
    public let uncommittedFiles: [String]

    public init(branch: String, head: String, commits: [WorkItemCommit], files: [WorkItemFileDiff], uncommittedFiles: [String] = []) {
        self.branch = branch
        self.head = head
        self.commits = commits
        self.files = files
        self.uncommittedFiles = uncommittedFiles
    }
}

/// What pushing would change on GitHub.
public struct UnpushedChanges: Equatable, Sendable {
    public let changes: BranchChanges
    /// Commits on GitHub that the worktree no longer has, for example after a rebase.
    public let replacedCommits: [WorkItemCommit]

    public init(changes: BranchChanges, replacedCommits: [WorkItemCommit] = []) {
        self.changes = changes
        self.replacedCommits = replacedCommits
    }
}

/// Reads and publishes the work in a worktree.
public protocol GitPublishing: Sendable {
    /// Compares the checked out branch with a branch on GitHub.
    func changes(inWorktree path: String, against base: String, in repository: Repository) async throws -> BranchChanges
    /// Compares the checked out branch with the same branch on GitHub.
    func unpushedChanges(inWorktree path: String, in repository: Repository) async throws -> UnpushedChanges
    /// Pushes a commit to a branch on GitHub. Later commits in the worktree are not published.
    ///
    /// With `replacingHistory`, commits that were rewritten in this worktree are replaced.
    /// Commits by others that the worktree never included are kept in any case, and the push fails.
    func push(worktree path: String, commit: String, to branch: String, replacingHistory: Bool, in repository: Repository) async throws
}

public struct RepositoryBranches: Equatable, Sendable {
    public let defaultBranch: String
    public let names: [String]

    public init(defaultBranch: String, names: [String]) {
        self.defaultBranch = defaultBranch
        self.names = names
    }
}

public struct NewPullRequest: Equatable, Sendable {
    public var title: String
    public var body: String
    /// The branch with the changes.
    public var source: String
    /// The branch to merge into.
    public var target: String

    public init(title: String, body: String, source: String, target: String) {
        self.title = title
        self.body = body
        self.source = source
        self.target = target
    }
}

/// Creates pull requests on GitHub.
public protocol GitHubPullRequests: Sendable {
    func branches(in repository: String) async throws -> RepositoryBranches
    /// The number of the open pull request from a branch of the same repository, if there is one.
    func openPullRequest(from branch: String, in repository: String) async throws -> Int?
    func createPullRequest(_ pullRequest: NewPullRequest, in repository: String) async throws -> Int
}
