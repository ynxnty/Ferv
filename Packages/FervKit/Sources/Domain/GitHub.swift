import Foundation

/// The result of checking the GitHub connection through `gh`.
public enum GitHubConnectionState: Equatable, Sendable {
    case notInstalled
    case notLoggedIn
    /// `gh` is installed and may be logged in, but checking the account failed (for example offline).
    case unavailable
    case connected(username: String)
}

/// The result of looking up a repository on GitHub.
public enum GitHubRepositoryLookup: Equatable, Sendable {
    case found(fullName: String)
    case notFound
    case unavailable
}

/// A GitHub API token that stays redacted when converted to text.
public struct GitHubToken: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let value: String

    public init(_ value: String) {
        self.value = value
    }

    /// The raw token for API requests. Do not write it to files or logs.
    public var rawValue: String { value }

    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }
}

/// Obtains a token for GitHub API calls. Kept separate so the login method can change later.
public protocol GitHubTokenProvider: Sendable {
    func token(executablePath: String) async -> GitHubToken?
}

/// Errors from GitHub API requests through `gh`.
public enum GitHubAPIError: Error, Equatable, Sendable {
    case rateLimited(until: Date)
    case offline
    case notInstalled
    case unauthorized
    case notFound
    case server(String)
}

/// The GitHub boundary. `gh` detection and authentication specifics stay in `GitHubClient`.
public protocol GitHub: Sendable {
    /// Finds the `gh` executable, including common install locations when PATH is minimal.
    func locateExecutable() async -> String?
    /// Checks whether `gh` is installed and logged in, and returns the logged-in username.
    func connection() async -> GitHubConnectionState
    /// Obtains an API token without writing it to files or logs.
    func token() async -> GitHubToken?
    /// Confirms that a repository exists and returns its canonical `owner/name`.
    func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup
    /// Returns the number of open issues and pull requests, or nil if it cannot be fetched.
    func openItemCount(_ fullName: String) async -> Int?
    /// Fetches every issue and pull request in a repository.
    func fetchWorkItems(in repository: String) async throws -> [WorkItemSummary]
    /// Fetches the full details of one issue or pull request.
    func fetchWorkItemDetail(_ id: WorkItemID) async throws -> WorkItemDetail
}
