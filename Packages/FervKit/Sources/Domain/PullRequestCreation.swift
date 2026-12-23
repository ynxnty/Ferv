/// What a branch adds to the branch it will be merged into.
public struct BranchChanges: Equatable, Sendable {
    public let branch: String
    /// Newest first.
    public let commits: [WorkItemCommit]
    public let files: [WorkItemFileDiff]
    /// Changed and untracked files that no commit contains.
    public let uncommittedFiles: [String]

    public init(branch: String, commits: [WorkItemCommit], files: [WorkItemFileDiff], uncommittedFiles: [String] = []) {
        self.branch = branch
        self.commits = commits
        self.files = files
        self.uncommittedFiles = uncommittedFiles
    }
}

/// Reads and publishes the work in a worktree.
public protocol GitPublishing: Sendable {
    /// Compares the checked out branch with a branch on GitHub.
    func changes(inWorktree path: String, against base: String, in repository: Repository) async throws -> BranchChanges
    /// Pushes the checked out branch under its own name, never overwriting commits on GitHub.
    func push(worktree path: String, branch: String, in repository: Repository) async throws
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
