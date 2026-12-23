import Domain
import Foundation

extension AgentClient: AgentRunner {
    public func signalReader() -> any AgentSignalReader { DevinSignalReader() }

    public func keys(for approval: AgentApproval) -> Data {
        switch approval {
        case .approve: return Data([0x0D]) // Return runs the selected choice, which is "Allow" at first.
        case .deny: return Data([0x1B]) // Escape
        }
    }

    public func start(_ launch: AgentLaunch) throws -> any TerminalProcess {
        let promptFile = try writePrompt(launch.prompt)
        let command = command(for: launch.profile, promptFile: promptFile.path, executablePath: launch.executablePath)
        do {
            // Apps opened from Finder have a minimal PATH. A login shell gives the agent the user's own.
            return try PseudoTerminal(
                executable: loginShell,
                arguments: ["-l", "-c", "exec \"$0\" \"$@\"", command.executable] + command.arguments,
                environment: terminalEnvironment,
                directory: launch.directory,
                size: launch.size,
                onExit: { try? FileManager.default.removeItem(at: promptFile) }
            )
        } catch {
            try? FileManager.default.removeItem(at: promptFile)
            throw error
        }
    }

    /// Prompts can contain private issue text, so only the user may read the file.
    private func writePrompt(_ prompt: String) throws -> URL {
        let directory = URL.cachesDirectory.appending(path: "Ferv/Prompts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let file = directory.appending(path: "\(UUID().uuidString).md")
        guard FileManager.default.createFile(
            atPath: file.path, contents: Data(prompt.utf8), attributes: [.posixPermissions: 0o600]
        ) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    private var loginShell: String {
        // Other shells, such as fish, do not share the syntax used to start the command.
        let shell = environment["SHELL"] ?? ""
        return ["zsh", "bash"].contains(URL(fileURLWithPath: shell).lastPathComponent) ? shell : "/bin/zsh"
    }

    private var terminalEnvironment: [String: String] {
        var result = environment
        result["TERM"] = "xterm-256color"
        result["COLORTERM"] = "truecolor"
        result["TERM_PROGRAM"] = "Ferv"
        // Apps opened from Finder have no locale, which breaks non-ASCII text.
        if result["LANG"] == nil, result["LC_ALL"] == nil { result["LANG"] = "en_US.UTF-8" }
        return result
    }
}
