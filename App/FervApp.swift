import AgentClient
import DesignSystem
import GitClient
import GitHubClient
import Persistence
import RepositoryFeature
import SessionFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

@main
struct FervApp: App {
    @State private var settings: SettingsModel
    @State private var repositories: RepositoryModel
    @State private var workItems: WorkItemModel
    @State private var worktrees: WorktreeModel
    @State private var sessions: SessionModel

    init() {
        let github = GitHubClient()
        let git = GitClient()
        let agent = AgentClient()
        let settings = SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: agent,
            github: github
        )
        let worktrees = WorktreeModel(git: git, store: UserDefaultsWorktreeStore())
        _settings = State(initialValue: settings)
        _repositories = State(initialValue: RepositoryModel(
            store: UserDefaultsRepositoryStore(),
            git: git,
            github: github
        ))
        _workItems = State(initialValue: WorkItemModel(
            github: github,
            cache: FileWorkItemCache()
        ))
        _worktrees = State(initialValue: worktrees)
        _sessions = State(initialValue: SessionModel(
            settings: settings.settings,
            worktrees: worktrees,
            git: git,
            agent: agent,
            draftStore: UserDefaultsSessionDraftStore()
        ))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .environment(repositories)
                .environment(workItems)
                .environment(worktrees)
                .environment(sessions)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
