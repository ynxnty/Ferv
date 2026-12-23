import Domain
import Foundation

/// Implements Domain's agent CLI protocol for Devin CLI.
/// Detection, authentication, and process invocation stay here (ADR 0001).
public struct AgentClient: AgentCLI {
    public typealias LoginLauncher = @Sendable (_ executablePath: String) async -> Bool

    let environment: [String: String]
    private let homeDirectory: URL
    private let appBundleDirectories: [URL]
    private let homebrewDirectories: [URL]
    private let loginLauncher: LoginLauncher
    let promptDirectory: URL

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        appBundleDirectories: [URL]? = nil,
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        loginLauncher: LoginLauncher? = nil,
        promptDirectory: URL = URL.cachesDirectory.appending(path: "Ferv/Prompts", directoryHint: .isDirectory)
    ) {
        self.environment = environment
        self.promptDirectory = promptDirectory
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
            return ExecutableLocator.isExecutable(path) ? path : nil
        }

        return ExecutableLocator.locate(
            expanded,
            environment: environment,
            homeDirectory: homeDirectory,
            extraDirectories: appBundleDirectories + homebrewDirectories
        )
    }

    public func authStatus(executablePath: String) async -> AgentAuthStatus {
        let output = await ProcessRunner.run(executablePath, ["auth", "status"])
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
        _ = await ProcessRunner.run(executablePath, ["auth", "logout"])
        return await authStatus(executablePath: executablePath)
    }

    public func command(for profile: CLIProfile, promptFile: String, executablePath: String?) -> AgentCommand {
        let values = [
            "model": profile.model,
            "permission_mode": profile.permissionMode.rawValue,
            "prompt_file": promptFile,
        ]
        var arguments = Self.tokenize(profile.argsTemplate).map { TemplateRenderer.render($0, values: values) }
        // In daemon mode, processes would outlive the terminal. The user's own configuration may ask for it.
        if !arguments.contains(where: { $0 == "--process-model" || $0.hasPrefix("--process-model=") }) {
            arguments = ["--process-model", "in-process"] + arguments
        }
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
        let output = await ProcessRunner.run(executablePath, ["models", "list"])
        if output.exitCode == 0 { return .success }
        let message = firstLine(output.standardError) ?? firstLine(output.standardOutput) ?? "Devin CLI returned an error."
        return .failure(message)
    }

    private func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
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
