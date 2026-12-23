import Domain
import SettingsFeature
import Testing

private final class InMemorySettingsRepository: SettingsRepository {
    var saved: Settings
    private(set) var saveCount = 0

    init(saved: Settings = Settings()) {
        self.saved = saved
    }

    func load() -> Settings { saved }

    func save(_ settings: Settings) {
        saved = settings
        saveCount += 1
    }
}

private actor FakeAgentCLI: AgentCLI {
    private var executablePath: String?
    private var authResult: AgentAuthStatus
    private var connectionResult: AgentConnectionResult
    private var signedOutResult: AgentAuthStatus
    private var signInChangesAuth: Bool
    private var signInSucceeds: Bool
    private var signInPaths: [String] = []
    private var signOutCalls = 0

    init(
        executablePath: String? = nil,
        authResult: AgentAuthStatus = .signedOut,
        connectionResult: AgentConnectionResult = .success,
        signedOutResult: AgentAuthStatus = .signedOut,
        signInChangesAuth: Bool = true,
        signInSucceeds: Bool = true
    ) {
        self.executablePath = executablePath
        self.authResult = authResult
        self.connectionResult = connectionResult
        self.signedOutResult = signedOutResult
        self.signInChangesAuth = signInChangesAuth
        self.signInSucceeds = signInSucceeds
    }

    func setExecutablePath(_ path: String?) { executablePath = path }
    func setAuthResult(_ status: AgentAuthStatus) { authResult = status }
    func setConnectionResult(_ result: AgentConnectionResult) { connectionResult = result }
    func setSignedOutResult(_ status: AgentAuthStatus) { signedOutResult = status }
    func recordedSignInPaths() -> [String] { signInPaths }
    func recordedSignOutCalls() -> Int { signOutCalls }

    func locateExecutable(preferredPath: String?) async -> String? { executablePath }
    func authStatus(executablePath: String) async -> AgentAuthStatus { authResult }

    func signIn(executablePath: String) async -> Bool {
        signInPaths.append(executablePath)
        if signInSucceeds && signInChangesAuth { authResult = .signedIn }
        return signInSucceeds
    }

    func signOut(executablePath: String) async -> AgentAuthStatus {
        signOutCalls += 1
        authResult = signedOutResult
        return signedOutResult
    }

    func testConnection(executablePath: String) async -> AgentConnectionResult { connectionResult }

    nonisolated func command(for profile: CLIProfile, promptFile: String, executablePath: String?) -> AgentCommand {
        AgentCommand(
            executable: executablePath ?? profile.binary,
            arguments: ["--model", profile.model, "--prompt-file", promptFile]
        )
    }
}

private actor FakeGitHub: GitHub {
    private var state: GitHubConnectionState
    private var currentToken: GitHubToken?

    init(state: GitHubConnectionState = .connected(username: "octocat"), token: GitHubToken? = nil) {
        self.state = state
        self.currentToken = token
    }

    func locateExecutable() async -> String? { "/opt/homebrew/bin/gh" }
    func connection() async -> GitHubConnectionState { state }
    func token() async -> GitHubToken? { currentToken }
    func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup { .notFound }
    func openItemCount(_ fullName: String) async -> Int? { nil }
    func fetchWorkItems(in repository: String) async throws -> [WorkItemSummary] { [] }
    func fetchWorkItemDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        throw GitHubAPIError.notFound
    }
}

@MainActor
@Test func modelLoadsPersistedSettings() {
    let repository = InMemorySettingsRepository(saved: Settings(language: .ja, appearance: .dark))

    let model = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())

    #expect(model.settings.language == .ja)
    #expect(model.settings.appearance == .dark)
}

@MainActor
@Test func changingLanguageUpdatesTranslationsAndSaves() {
    let repository = InMemorySettingsRepository()
    let model = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())

    model.setLanguage(.ja)

    #expect(model.settings.language == .ja)
    #expect(model.translate("Language") == "言語")
    #expect(repository.saved.language == .ja)
    #expect(repository.saveCount == 1)
}

@MainActor
@Test func changingAppearanceIsRestoredAfterRelaunch() {
    let repository = InMemorySettingsRepository()
    let model = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())

    model.toggleAppearance()
    #expect(model.settings.appearance == .dark)

    let relaunched = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())
    #expect(relaunched.settings.appearance == .dark)
}

@MainActor
@Test func refreshReportsNotInstalled() async {
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: FakeAgentCLI(), github: FakeGitHub())

    await model.refreshCLI()

    #expect(model.cliStatus == .notInstalled)
    #expect(model.authStatus == .unknown)
}

@MainActor
@Test func refreshReportsInstalledPathAndSignedInState() async {
    let agent = FakeAgentCLI(executablePath: "/Applications/Devin.app/devin", authResult: .signedIn)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())

    await model.refreshCLI()

    #expect(model.cliStatus == .installed(path: "/Applications/Devin.app/devin"))
    #expect(model.authStatus == .signedIn)
}

@MainActor
@Test func signInRefreshesUntilTheCLIReportsSignedIn() async {
    let path = "/Applications/Devin.app/devin"
    let agent = FakeAgentCLI(executablePath: path, authResult: .signedOut, signInChangesAuth: true)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())
    await model.refreshCLI()

    await model.signIn()

    #expect(model.authStatus == .signedIn)
    #expect(!model.isSigningIn)
    #expect(await agent.recordedSignInPaths() == [path])
}

@MainActor
@Test func signInReportsWhenTheCLIScreenCannotOpen() async {
    let path = "/Applications/Devin.app/devin"
    let agent = FakeAgentCLI(executablePath: path, authResult: .signedOut, signInSucceeds: false)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())
    await model.refreshCLI()

    await model.signIn()

    #expect(model.signInFailed)
    #expect(!model.isSigningIn)
    #expect(model.authStatus == .signedOut)
}

@MainActor
@Test func signOutUsesTheCLIResult() async {
    let path = "/Applications/Devin.app/devin"
    let agent = FakeAgentCLI(executablePath: path, authResult: .signedIn, signedOutResult: .signedOut)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())
    await model.refreshCLI()

    await model.signOut()

    #expect(model.authStatus == .signedOut)
    #expect(await agent.recordedSignOutCalls() == 1)
}

@MainActor
@Test func connectionTestShowsSuccessAndFailure() async {
    let path = "/Applications/Devin.app/devin"
    let agent = FakeAgentCLI(executablePath: path, authResult: .signedIn)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())
    await model.refreshCLI()

    await model.testConnection()
    #expect(model.connectionTest == .success)

    await agent.setConnectionResult(.failure("Error: Not logged in."))
    await model.testConnection()
    #expect(model.connectionTest == .failure("Error: Not logged in."))
}

@MainActor
@Test func savingProfilePersistsItAndDetectsUsingTheNewBinary() async {
    let repository = InMemorySettingsRepository()
    let agent = FakeAgentCLI(executablePath: "/opt/bin/custom-devin", authResult: .signedIn)
    let model = SettingsModel(repository: repository, agentClient: agent, github: FakeGitHub())
    var profile = CLIProfile.devinCLI
    profile.binary = "custom-devin"
    profile.model = "swe-3"
    profile.permissionMode = .autonomous

    await model.save(
        profile: profile,
        templates: model.settings.templates,
        repositoryInstructions: model.settings.repositoryInstructions
    )

    #expect(repository.saved.cliProfile == profile)
    #expect(model.cliStatus == .installed(path: "/opt/bin/custom-devin"))
    #expect(model.authStatus == .signedIn)
}

@MainActor
@Test func savingTemplatesAndRepositoryInstructionsPersistsBothLanguages() async {
    let repository = InMemorySettingsRepository()
    let model = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())
    var templates = DefaultPromptTemplates.templatesByLanguage
    templates[.en]?[0].body = "English {{id}}"
    templates[.ja]?[0].body = "日本語 {{id}}"

    await model.save(
        profile: model.settings.cliProfile,
        templates: templates,
        repositoryInstructions: ["acme/web": "Use tabs."]
    )

    #expect(repository.saved.templates[.en]?[0].body == "English {{id}}")
    #expect(repository.saved.templates[.ja]?[0].body == "日本語 {{id}}")
    #expect(repository.saved.repositoryInstructions == ["acme/web": "Use tabs."])

    let relaunched = SettingsModel(repository: repository, agentClient: FakeAgentCLI(), github: FakeGitHub())
    #expect(relaunched.settings.templates(for: .ja)[0].body == "日本語 {{id}}")
    #expect(relaunched.settings.additionalInstructions(for: "acme/web") == "Use tabs.")
    #expect(relaunched.settings.additionalInstructions(for: "acme/api") == "")
}

@MainActor
@Test func commandPreviewUsesTheResolvedPathUntilTheBinaryIsEdited() async {
    let path = "/Applications/Devin.app/devin"
    let agent = FakeAgentCLI(executablePath: path, authResult: .signedOut)
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: agent, github: FakeGitHub())
    await model.refreshCLI()
    var profile = CLIProfile.devinCLI
    profile.model = "my model; rm -rf /"

    let installedCommand = model.command(for: profile, promptFile: "/tmp/my prompt.md")
    #expect(installedCommand.executable == path)
    #expect(model.commandPreview(for: profile, promptFile: "/tmp/my prompt.md") == installedCommand.preview)

    profile.binary = "/opt/custom/devin"
    let draftCommand = model.command(for: profile, promptFile: "/tmp/my prompt.md")
    #expect(draftCommand.executable == "/opt/custom/devin")
    #expect(model.commandPreview(for: profile, promptFile: "/tmp/my prompt.md") == draftCommand.preview)
}

@MainActor
@Test func refreshGitHubReportsTheLoggedInUsername() async {
    let github = FakeGitHub(state: .connected(username: "octocat"))
    let model = SettingsModel(repository: InMemorySettingsRepository(), agentClient: FakeAgentCLI(), github: github)

    await model.refreshGitHub()

    #expect(model.githubConnection == .connected(username: "octocat"))
    #expect(model.githubSetup == nil)
    #expect(!model.isCheckingGitHub)
}

@MainActor
@Test func refreshGitHubShowsHowToInstallGhWhenMissing() async {
    let model = SettingsModel(
        repository: InMemorySettingsRepository(),
        agentClient: FakeAgentCLI(),
        github: FakeGitHub(state: .notInstalled)
    )

    await model.refreshGitHub()

    #expect(model.githubConnection == .notInstalled)
    #expect(model.githubSetup == SettingsModel.GitHubSetup(
        guidance: "Install GitHub CLI with `brew install gh`, then check again.",
        command: "brew install gh"
    ))
}

@MainActor
@Test func refreshGitHubShowsHowToLogInWhenNotLoggedIn() async {
    let model = SettingsModel(
        repository: InMemorySettingsRepository(),
        agentClient: FakeAgentCLI(),
        github: FakeGitHub(state: .notLoggedIn)
    )

    await model.refreshGitHub()

    #expect(model.githubConnection == .notLoggedIn)
    #expect(model.githubSetup == SettingsModel.GitHubSetup(
        guidance: "Run `gh auth login` in a terminal, then check again.",
        command: "gh auth login"
    ))
}

@MainActor
@Test func refreshGitHubShowsNetworkGuidanceWhenGitHubIsUnreachable() async {
    let model = SettingsModel(
        repository: InMemorySettingsRepository(),
        agentClient: FakeAgentCLI(),
        github: FakeGitHub(state: .unavailable)
    )

    await model.refreshGitHub()

    #expect(model.githubConnection == .unavailable)
    #expect(model.githubSetup == SettingsModel.GitHubSetup(
        guidance: "Could not reach GitHub. Check your network connection and try again.",
        command: nil
    ))
}

@MainActor
@Test func githubGuidanceIsLocalized() async {
    let model = SettingsModel(
        repository: InMemorySettingsRepository(saved: Settings(language: .ja)),
        agentClient: FakeAgentCLI(),
        github: FakeGitHub(state: .notLoggedIn)
    )

    await model.refreshGitHub()

    #expect(model.githubSetup?.guidance == "ターミナルで `gh auth login` を実行してから再確認してください。")
}
