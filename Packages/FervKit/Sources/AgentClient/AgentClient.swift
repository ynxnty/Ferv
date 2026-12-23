import Domain
import Foundation

/// Implements Domain's agent CLI protocol for Devin CLI.
/// Detection, authentication, and process invocation stay here (ADR 0001).
public struct AgentClient: AgentCLI {
    public typealias LoginLauncher = @Sendable (_ executablePath: String) async -> Void

    private let environment: [String: String]
    private let homeDirectory: URL
    private let appBundleDirectories: [URL]
    private let homebrewDirectories: [URL]
    private let loginLauncher: LoginLauncher

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        appBundleDirectories: [URL] = AgentClient.defaultAppBundleDirectories(),
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        loginLauncher: LoginLauncher? = nil
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.appBundleDirectories = appBundleDirectories
        self.homebrewDirectories = homebrewDirectories
        self.loginLauncher = loginLauncher ?? AgentClient.openLoginInTerminal
    }

    public static func defaultAppBundleDirectories() -> [URL] {
        let relative = "Devin.app/Contents/Resources/app/extensions/windsurf/devin/bin"
        return [
            URL(fileURLWithPath: "/Applications").appendingPathComponent(relative),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/\(relative)"),
        ]
    }

    public func locateExecutable(preferredPath: String?) async -> String? {
        let requested = preferredPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = requested.isEmpty ? "devin" : requested
        let expanded = NSString(string: name).expandingTildeInPath

        if expanded.contains("/") {
            let path = URL(fileURLWithPath: expanded).standardizedFileURL.path
            return isExecutable(path) ? path : nil
        }

        for directory in searchDirectories() {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(expanded).path
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }

    public func authStatus(executablePath: String) async -> AgentAuthStatus {
        let output = await run(executablePath, ["auth", "status"])
        let firstLine = output.standardOutput
            .split(whereSeparator: \.isNewline)
            .first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return firstLine.hasPrefix("Logged in") ? .signedIn : .signedOut
    }

    public func signIn(executablePath: String) async {
        await loginLauncher(executablePath)
    }

    public func signOut(executablePath: String) async -> AgentAuthStatus {
        _ = await run(executablePath, ["auth", "logout"])
        return await authStatus(executablePath: executablePath)
    }

    public func testConnection(executablePath: String) async -> AgentConnectionResult {
        let output = await run(executablePath, ["models", "list"])
        if output.exitCode == 0 { return .success }
        let message = firstLine(output.standardError) ?? firstLine(output.standardOutput) ?? "Devin CLI returned an error."
        return .failure(message)
    }

    private func searchDirectories() -> [String] {
        var directories: [String] = []
        if let path = environment["PATH"] {
            directories += path.split(separator: ":").map(String.init).filter { !$0.isEmpty }
        }
        directories += appBundleDirectories.map(\.path)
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

    private func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private struct ProcessOutput: Sendable {
        let exitCode: Int32
        let standardOutput: String
        let standardError: String
    }

    private func run(_ executablePath: String, _ arguments: [String]) async -> ProcessOutput {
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
            let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return ProcessOutput(
                exitCode: process.terminationStatus,
                standardOutput: String(decoding: outputData, as: UTF8.self),
                standardError: String(decoding: errorData, as: UTF8.self)
            )
        } catch {
            return ProcessOutput(exitCode: -1, standardOutput: "", standardError: error.localizedDescription)
        }
    }

    /// Opens Terminal so the user completes `devin auth login` on the CLI's own screen.
    public static func openLoginInTerminal(executablePath: String) async {
        let command = [executablePath, "auth", "login"].map(AgentCommand.shellQuoted).joined(separator: " ")
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
