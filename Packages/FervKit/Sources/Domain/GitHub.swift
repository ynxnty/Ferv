/// The result of checking the GitHub connection through `gh`.
public enum GitHubConnectionState: Equatable, Sendable {
    case notInstalled
    case notLoggedIn
    /// `gh` is installed and may be logged in, but checking the account failed (for example offline).
    case unavailable
    case connected(username: String)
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

/// The GitHub boundary. `gh` detection and authentication specifics stay in `GitHubClient`.
public protocol GitHub: Sendable {
    /// Finds the `gh` executable, including common install locations when PATH is minimal.
    func locateExecutable() async -> String?
    /// Checks whether `gh` is installed and logged in, and returns the logged-in username.
    func connection() async -> GitHubConnectionState
    /// Obtains an API token without writing it to files or logs.
    func token() async -> GitHubToken?
}
