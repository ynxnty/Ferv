import Domain
import Foundation
import Observation

/// Holds the user's settings and saves every change as soon as it is made.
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

    private let repository: any SettingsRepository
    private let agentClient: any AgentCLI

    public init(repository: any SettingsRepository, agentClient: any AgentCLI) {
        self.repository = repository
        self.agentClient = agentClient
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

    public func saveCLIProfile(_ profile: CLIProfile) async {
        await save(
            profile: profile,
            templates: settings.templates,
            repositoryInstructions: settings.repositoryInstructions
        )
    }

    public func save(
        profile: CLIProfile,
        templates: [Language: [PromptTemplate]],
        repositoryInstructions: [String: String]
    ) async {
        settings.cliProfile = profile
        settings.templates = templates
        settings.repositoryInstructions = repositoryInstructions
        repository.save(settings)
        await refreshCLI()
    }

    public func templates(for language: Language) -> [PromptTemplate] {
        settings.templates(for: language)
    }

    public func additionalInstructions(for repository: String) -> String {
        settings.additionalInstructions(for: repository)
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
        for attempt in 0..<Self.signInPollAttempts {
            if Task.isCancelled { break }
            let status = await agentClient.authStatus(executablePath: path)
            if status == .signedIn {
                authStatus = .signedIn
                break
            }
            if attempt < Self.signInPollAttempts - 1 {
                do {
                    try await Task.sleep(for: Self.signInPollInterval)
                } catch {
                    break
                }
            }
        }
        if authStatus != .signedIn { signInFailed = true }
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

    public func command(for profile: CLIProfile, promptFile: String) -> AgentCommand {
        let executable: String
        if case .installed(let path) = cliStatus {
            executable = path
        } else {
            executable = profile.binary
        }
        return profile.command(promptFile: promptFile, executable: executable)
    }

    public func commandPreview(for profile: CLIProfile, promptFile: String = "/tmp/prompt.md") -> String {
        command(for: profile, promptFile: promptFile).preview
    }
}
