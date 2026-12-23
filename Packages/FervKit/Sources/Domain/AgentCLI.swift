import Foundation

/// The result of `devin auth status`.
public enum AgentAuthStatus: Equatable, Sendable {
    case unknown
    case signedIn
    case signedOut
}

/// The result of trying to reach the agent CLI's backend.
public enum AgentConnectionResult: Equatable, Sendable {
    case success
    case failure(String)
}

/// An executable and the exact argument list passed to it.
public struct AgentCommand: Equatable, Sendable {
    public let executable: String
    public let arguments: [String]

    public init(executable: String, arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    /// A copy-pasteable command that matches the arguments passed to the process.
    public var preview: String {
        ([executable] + arguments).map(Self.shellQuoted).joined(separator: " ")
    }

    public static func shellQuoted(_ argument: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if !argument.isEmpty, argument.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return argument
        }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// The agent CLI boundary. Devin CLI specifics stay in `AgentClient` (ADR 0001).
public protocol AgentCLI: Sendable {
    func locateExecutable(preferredPath: String?) async -> String?
    func authStatus(executablePath: String) async -> AgentAuthStatus
    /// Launches the CLI's own sign-in screen. Returns false if the screen could not be opened.
    func signIn(executablePath: String) async -> Bool
    func signOut(executablePath: String) async -> AgentAuthStatus
    func testConnection(executablePath: String) async -> AgentConnectionResult
}

public extension CLIProfile {
    /// Builds the command from the profile's argument template.
    /// Values are substituted after splitting the template, so spaces and shell
    /// metacharacters in a value stay inside one argument.
    func command(promptFile: String, executable: String? = nil) -> AgentCommand {
        let values = [
            "model": model,
            "permission_mode": permissionMode.rawValue,
            "prompt_file": promptFile,
        ]
        var arguments = Self.tokenize(argsTemplate).map { TemplateRenderer.render($0, values: values) }
        if permissionMode == .autonomous && !arguments.contains("--sandbox") {
            arguments.append("--sandbox")
        }
        return AgentCommand(executable: executable ?? binary, arguments: arguments)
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
}
