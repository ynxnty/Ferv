import Domain
import Foundation
import Observation

/// Holds the user's settings. Language and appearance save immediately; the CLI
/// profile, prompt templates, and repository instructions save when the sheet saves them.
@MainActor
@Observable
public final class SettingsModel {
    public enum CLIStatus: Equatable, Sendable {
        case checking
        case installed(path: String)
        case notInstalled
    }

    public enum ConnectionTestState: Equatable, Sendable {
        case idle
        case testing
        case success
        case failure(String)
    }

    public private(set) var settings: Settings
    public private(set) var cliStatus: CLIStatus = .checking
    public private(set) var authStatus: AgentAuthStatus = .unknown
    public private(set) var connectionTest: ConnectionTestState = .idle
    public private(set) var isSigningIn = false
    public private(set) var signInFailed = false
    public private(set) var githubConnection: GitHubConnectionState?
    public private(set) var isCheckingGitHub = false

    private let repository: any SettingsRepository
    private let agentClient: any AgentCLI
    private let github: any GitHub

    public init(repository: any SettingsRepository, agentClient: any AgentCLI, github: any GitHub) {
        self.repository = repository
        self.agentClient = agentClient
        self.github = github
        self.settings = repository.load()
    }

    public func setLanguage(_ language: Language) {
        guard settings.language != language else { return }
        settings.language = language
        repository.save(settings)
    }

    public func setAppearance(_ appearance: Appearance) {
        guard settings.appearance != appearance else { return }
        settings.appearance = appearance
        repository.save(settings)
    }

    public func toggleAppearance() {
        setAppearance(settings.appearance == .dark ? .light : .dark)
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(settings.language, text, vars)
    }

    public func save(
        profile: CLIProfile,
        templates: [Language: [PromptTemplate]],
        repositoryInstructions: [String: String]
    ) async {
        let profileChanged = profile != settings.cliProfile
        settings.cliProfile = profile
        settings.templates = templates
        settings.repositoryInstructions = repositoryInstructions
        repository.save(settings)
        if profileChanged {
            await refreshCLI()
        }
    }

    public func refreshCLI() async {
        cliStatus = .checking
        authStatus = .unknown
        connectionTest = .idle
        guard let path = await agentClient.locateExecutable(preferredPath: settings.cliProfile.binary) else {
            cliStatus = .notInstalled
            return
        }
        cliStatus = .installed(path: path)
        authStatus = await agentClient.authStatus(executablePath: path)
    }

    private static let signInPollInterval: Duration = .seconds(1)
    private static let signInPollAttempts = 300

    public func signIn() async {
        guard case .installed(let path) = cliStatus else { return }
        connectionTest = .idle
        signInFailed = false
        isSigningIn = true
        guard await agentClient.signIn(executablePath: path) else {
            signInFailed = true
            isSigningIn = false
            return
        }
        var cancelled = false
        for attempt in 0..<Self.signInPollAttempts {
            if Task.isCancelled {
                cancelled = true
                break
            }
            let status = await agentClient.authStatus(executablePath: path)
            if status == .signedIn {
                authStatus = .signedIn
                break
            }
            if attempt < Self.signInPollAttempts - 1 {
                do {
                    try await Task.sleep(for: Self.signInPollInterval)
                } catch {
                    cancelled = true
                    break
                }
            }
        }
        if !cancelled && authStatus != .signedIn { signInFailed = true }
        isSigningIn = false
    }

    public func signOut() async {
        guard case .installed(let path) = cliStatus else { return }
        connectionTest = .idle
        authStatus = await agentClient.signOut(executablePath: path)
    }

    public func testConnection() async {
        guard case .installed(let path) = cliStatus else { return }
        connectionTest = .testing
        let result = await agentClient.testConnection(executablePath: path)
        switch result {
        case .success:
            connectionTest = .success
        case .failure(let message):
            connectionTest = .failure(message)
        }
    }

    public struct GitHubSetup: Equatable, Sendable {
        public let guidance: String
        public let command: String?

        public init(guidance: String, command: String?) {
            self.guidance = guidance
            self.command = command
        }
    }

    public func refreshGitHub() async {
        isCheckingGitHub = true
        githubConnection = await github.connection()
        isCheckingGitHub = false
    }

    public var githubSetup: GitHubSetup? {
        switch githubConnection {
        case .notInstalled:
            return GitHubSetup(
                guidance: translate("Install GitHub CLI with `brew install gh`, then check again."),
                command: "brew install gh"
            )
        case .notLoggedIn:
            return GitHubSetup(
                guidance: translate("Run `gh auth login` in a terminal, then check again."),
                command: "gh auth login"
            )
        case .unavailable:
            return GitHubSetup(
                guidance: translate("Could not reach GitHub. Check your network connection and try again."),
                command: nil
            )
        case .connected, .none:
            return nil
        }
    }

    public func command(for profile: CLIProfile, promptFile: String) -> AgentCommand {
        let executable: String?
        if profile.binary == settings.cliProfile.binary, case .installed(let path) = cliStatus {
            executable = path
        } else {
            executable = nil
        }
        return agentClient.command(for: profile, promptFile: promptFile, executablePath: executable)
    }

    public func commandPreview(for profile: CLIProfile, promptFile: String = "/tmp/prompt.md") -> String {
        command(for: profile, promptFile: promptFile).preview
    }
}
