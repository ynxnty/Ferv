import Domain
import Foundation

/// Implements Domain's GitHub protocol through the `gh` CLI.
public struct GitHubClient: GitHub {
    private let environment: [String: String]
    private let homeDirectory: URL
    private let homebrewDirectories: [URL]
    private let tokenProvider: any GitHubTokenProvider

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        tokenProvider: any GitHubTokenProvider = GhTokenProvider()
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.homebrewDirectories = homebrewDirectories
        self.tokenProvider = tokenProvider
    }

    public func locateExecutable() async -> String? {
        ExecutableLocator.locate(
            "gh",
            environment: environment,
            homeDirectory: homeDirectory,
            extraDirectories: homebrewDirectories
        )
    }

    public func connection() async -> GitHubConnectionState {
        guard let path = await locateExecutable() else { return .notInstalled }
        // Reading the saved username works even when GitHub is unreachable.
        if let username = await configuredUsername(path) {
            return .connected(username: username)
        }
        let output = await ProcessRunner.run(path, ["api", "user", "--jq", ".login"])
        if output.exitCode == 0 {
            let username = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !username.isEmpty { return .connected(username: username) }
            return .unavailable
        }
        let error = output.standardError.lowercased()
        if output.exitCode == 4 || error.contains("not logged") || error.contains("auth login") {
            return .notLoggedIn
        }
        return .unavailable
    }

    private func configuredUsername(_ path: String) async -> String? {
        let output = await ProcessRunner.run(path, ["config", "get", "-h", "github.com", "user"])
        guard output.exitCode == 0 else { return nil }
        let username = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return username.isEmpty ? nil : username
    }

    public func token() async -> GitHubToken? {
        guard let path = await locateExecutable() else { return nil }
        return await tokenProvider.token(executablePath: path)
    }

    public func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup {
        guard let path = await locateExecutable() else { return .unavailable }
        let output = await ProcessRunner.run(path, ["api", "repos/\(fullName)", "--jq", ".full_name"])
        if output.exitCode == 0 {
            let canonical = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            return canonical.isEmpty ? .unavailable : .found(fullName: canonical)
        }
        let error = output.standardError.lowercased()
        if error.contains("not found") || error.contains("http 404") {
            return .notFound
        }
        return .unavailable
    }

    public func openItemCount(_ fullName: String) async -> Int? {
        guard let path = await locateExecutable() else { return nil }
        let output = await ProcessRunner.run(path, ["api", "repos/\(fullName)", "--jq", ".open_issues_count"])
        guard output.exitCode == 0 else { return nil }
        return Int(output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Obtains an API token from `gh auth token`.
public struct GhTokenProvider: GitHubTokenProvider {
    public init() {}

    public func token(executablePath: String) async -> GitHubToken? {
        let output = await ProcessRunner.run(executablePath, ["auth", "token"])
        guard output.exitCode == 0 else { return nil }
        let value = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : GitHubToken(value)
    }
}
