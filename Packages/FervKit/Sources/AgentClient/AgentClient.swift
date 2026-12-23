import Domain
import Foundation

/// Implements Domain's agent CLI protocol for Devin CLI.
/// Detection, authentication, and process invocation stay here (ADR 0001).
public struct AgentClient: AgentCLI {
    public typealias LoginLauncher = @Sendable (_ executablePath: String) async -> Bool

    private let environment: [String: String]
    private let homeDirectory: URL
    private let appBundleDirectories: [URL]
    private let homebrewDirectories: [URL]
    private let loginLauncher: LoginLauncher

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        appBundleDirectories: [URL]? = nil,
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        loginLauncher: LoginLauncher? = nil
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.appBundleDirectories = appBundleDirectories ?? AgentClient.defaultAppBundleDirectories(homeDirectory: homeDirectory)
        self.homebrewDirectories = homebrewDirectories
        self.loginLauncher = loginLauncher ?? AgentClient.openLoginInTerminal
    }

    public static func defaultAppBundleDirectories(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let relative = "Devin.app/Contents/Resources/app/extensions/windsurf/devin/bin"
        return [
            URL(fileURLWithPath: "/Applications").appendingPathComponent(relative),
            homeDirectory.appendingPathComponent("Applications/\(relative)"),
        ]
    }

    public func locateExecutable(preferredPath: String?) async -> String? {
        let requested = preferredPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = requested.isEmpty ? CLIProfile.devinCLI.binary : requested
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
        if output.launchFailed { return .unknown }
        let firstLine = output.standardOutput
            .split(whereSeparator: \.isNewline)
            .first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return firstLine.hasPrefix("Logged in") ? .signedIn : .signedOut
    }

    public func signIn(executablePath: String) async -> Bool {
        await loginLauncher(executablePath)
    }

    public func signOut(executablePath: String) async -> AgentAuthStatus {
        _ = await run(executablePath, ["auth", "logout"])
        return await authStatus(executablePath: executablePath)
    }

    public func command(for profile: CLIProfile, promptFile: String, executablePath: String?) -> AgentCommand {
        let values = [
            "model": profile.model,
            "permission_mode": profile.permissionMode.rawValue,
            "prompt_file": promptFile,
        ]
        var arguments = Self.tokenize(profile.argsTemplate).map { TemplateRenderer.render($0, values: values) }
        if profile.permissionMode == .autonomous && !arguments.contains("--sandbox") {
            arguments.append("--sandbox")
        }
        return AgentCommand(executable: executablePath ?? profile.binary, arguments: arguments)
    }

    /// Splits a template into arguments without invoking a shell.
    static func tokenize(_ template: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var hasToken = false

        for character in template {
            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                hasToken = true
            } else if character == "\"" || character == "'" {
                quote = character
                hasToken = true
            } else if character.isWhitespace {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
            } else {
                current.append(character)
                hasToken = true
            }
        }
        if hasToken { tokens.append(current) }
        return tokens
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
        var launchFailed = false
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
            async let outputData = readToEnd(outputPipe.fileHandleForReading)
            async let errorData = readToEnd(errorPipe.fileHandleForReading)
            let (output, error) = await (outputData, errorData)
            process.waitUntilExit()
            return ProcessOutput(
                exitCode: process.terminationStatus,
                standardOutput: String(decoding: output, as: UTF8.self),
                standardError: String(decoding: error, as: UTF8.self)
            )
        } catch {
            return ProcessOutput(exitCode: -1, standardOutput: "", standardError: error.localizedDescription, launchFailed: true)
        }
    }

    private func readToEnd(_ handle: FileHandle) async -> Data {
        (try? await handle.readToEnd()) ?? Data()
    }

    /// Opens Terminal so the user completes the CLI's manual sign-in flow on its own screen.
    public static func openLoginInTerminal(executablePath: String) async -> Bool {
        let command = [executablePath, "auth", "login", "--force-manual-token-flow"].map(AgentCommand.shellQuoted).joined(separator: " ")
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
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
