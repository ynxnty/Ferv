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
        for directory in searchDirectories() {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent("gh").path
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }

    public func connection() async -> GitHubConnectionState {
        guard let path = await locateExecutable() else { return .notInstalled }
        let output = await run(path, ["api", "user", "--jq", ".login"])
        guard output.exitCode == 0 else { return .notLoggedIn }
        let username = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty else { return .notLoggedIn }
        return .connected(username: username)
    }

    public func token() async -> GitHubToken? {
        guard let path = await locateExecutable() else { return nil }
        return await tokenProvider.token(executablePath: path)
    }

    private func searchDirectories() -> [String] {
        var directories: [String] = []
        if let path = environment["PATH"] {
            directories += path.split(separator: ":").map(String.init).filter { !$0.isEmpty }
        }
        directories += homebrewDirectories.map(\.path)
        directories.append(homeDirectory.appendingPathComponent(".local/bin").path)
        return directories
    }

    private func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }
}

struct ProcessOutput: Sendable {
    let exitCode: Int32
    let standardOutput: String
    let standardError: String
}

func run(_ executablePath: String, _ arguments: [String]) async -> ProcessOutput {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executablePath)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    let outputPipe = Pipe()
    let errorPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = errorPipe

    do {
        try process.run()
        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let error = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ProcessOutput(
            exitCode: process.terminationStatus,
            standardOutput: String(decoding: output, as: UTF8.self),
            standardError: String(decoding: error, as: UTF8.self)
        )
    } catch {
        return ProcessOutput(
            exitCode: -1,
            standardOutput: "",
            standardError: error.localizedDescription
        )
    }
}

/// Obtains an API token from `gh auth token`.
public struct GhTokenProvider: GitHubTokenProvider {
    public init() {}

    public func token(executablePath: String) async -> GitHubToken? {
        let output = await run(executablePath, ["auth", "token"])
        guard output.exitCode == 0 else { return nil }
        let value = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : GitHubToken(value)
    }
}
