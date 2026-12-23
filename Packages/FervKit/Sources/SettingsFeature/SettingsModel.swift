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

    public enum AuthStatus: Equatable, Sendable {
        case unknown
        case signedIn
        case signedOut
    }

    public enum ConnectionTestState: Equatable, Sendable {
        case idle
        case testing
        case success
        case failure(String)
    }

    public private(set) var settings: Settings
    public private(set) var cliStatus: CLIStatus = .checking
    public private(set) var authStatus: AuthStatus = .unknown
    public private(set) var connectionTest: ConnectionTestState = .idle
    public private(set) var isSigningIn = false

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
        settings.cliProfile = profile
        repository.save(settings)
        await refreshCLI()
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
        let status = await agentClient.authStatus(executablePath: path)
        authStatus = status == .signedIn ? .signedIn : .signedOut
    }

    public func signIn() async {
        guard case .installed(let path) = cliStatus else { return }
        connectionTest = .idle
        isSigningIn = true
        await agentClient.signIn(executablePath: path)
        for attempt in 0..<300 {
            let status = await agentClient.authStatus(executablePath: path)
            if status == .signedIn {
                authStatus = .signedIn
                break
            }
            if attempt < 299 {
                try? await Task.sleep(for: .seconds(1))
            }
        }
        isSigningIn = false
    }

    public func signOut() async {
        guard case .installed(let path) = cliStatus else { return }
        connectionTest = .idle
        let status = await agentClient.signOut(executablePath: path)
        authStatus = status == .signedIn ? .signedIn : .signedOut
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

    public func commandPreview(for profile: CLIProfile, promptFile: String = "/tmp/prompt-412.md") -> String {
        command(for: profile, promptFile: promptFile).preview
    }
}
