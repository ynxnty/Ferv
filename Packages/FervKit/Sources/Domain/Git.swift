/// The result of checking whether a folder is the local clone of a GitHub repository.
public enum GitRepositoryCheck: Equatable, Sendable {
    case valid(root: String)
    case notGitRepository
    case remoteMismatch(remotes: [String])
}

/// The Git boundary. `GitClient` implements it by running `git`.
public protocol Git: Sendable {
    func checkRepository(at path: String, expected: RepositorySlug) async -> GitRepositoryCheck
}
