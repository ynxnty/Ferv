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

    public func conversations(in directory: String, executablePath: String) async -> [AgentConversation]? {
        struct Entry: Decodable {
            let id: String
            let last_activity_at: Double
        }
        let output = await ProcessRunner.run(
            executablePath, ["list", "--format", "json", "--process-model", "in-process"], directory: directory,
            timeout: .seconds(15)
        )
        guard output.exitCode == 0,
              let entries = try? JSONDecoder().decode([Entry].self, from: Data(output.standardOutput.utf8)) else { return nil }
        return entries.map { AgentConversation(id: $0.id, lastActivityAt: Date(timeIntervalSince1970: $0.last_activity_at)) }
    }

    public func start(_ launch: AgentLaunch) throws -> any TerminalProcess {
        let promptFile: URL?
        let command: AgentCommand
        switch launch.start {
        case .prompt(let prompt):
            let file = try writePrompt(prompt)
            promptFile = file
            command = self.command(for: launch.profile, promptFile: file.path, executablePath: launch.executablePath)
        case .resume(let conversationID):
            promptFile = nil
            command = resumeCommand(for: launch.profile, conversationID: conversationID, executablePath: launch.executablePath)
        }
        let removePromptFile: @Sendable () -> Void = {
            if let promptFile { try? FileManager.default.removeItem(at: promptFile) }
        }
        do {
            // Apps opened from Finder have a minimal PATH. A login shell gives the agent the user's own.
            return try PseudoTerminal(
                executable: loginShell,
                arguments: ["-l", "-c", "exec \"$0\" \"$@\"", command.executable] + command.arguments,
                environment: terminalEnvironment,
                directory: launch.directory,
                size: launch.size,
                onExit: removePromptFile
            )
        } catch {
            removePromptFile()
            throw error
        }
    }

    /// The profile's command without the prompt, which the conversation already contains.
    public func resumeCommand(for profile: CLIProfile, conversationID: String, executablePath: String?) -> AgentCommand {
        let marker = "\u{0}"
        var command = command(for: profile, promptFile: marker, executablePath: executablePath)
        var arguments: [String] = []
        for argument in command.arguments {
            if argument == marker {
                // `--prompt-file {{prompt_file}}`: the option goes as well.
                if arguments.last?.hasPrefix("-") == true { arguments.removeLast() }
            } else if !argument.contains(marker) {
                arguments.append(argument)
            }
        }
        command = AgentCommand(executable: command.executable, arguments: arguments + ["--resume", conversationID])
        return command
    }

    /// Prompts can contain private issue text, so only the user may read the file.
    private func writePrompt(_ prompt: String) throws -> URL {
        let directory = promptDirectory
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        removeAbandonedPrompts(in: directory)
        let file = directory.appending(path: "\(UUID().uuidString).md")
        guard FileManager.default.createFile(
            atPath: file.path, contents: Data(prompt.utf8), attributes: [.posixPermissions: 0o600]
        ) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    /// Files stay behind if Ferv is killed. The CLI only reads them while it starts.
    private func removeAbandonedPrompts(in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for file in files where file.pathExtension == "md" {
            let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, modified < Date().addingTimeInterval(-24 * 60 * 60) { try? FileManager.default.removeItem(at: file) }
        }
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
