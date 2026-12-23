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

    init() {
        let github = GitHubClient()
        let git = GitClient()
        _settings = State(initialValue: SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: AgentClient(),
            github: github
        ))
        _repositories = State(initialValue: RepositoryModel(
            store: UserDefaultsRepositoryStore(),
            git: git,
            github: github
        ))
        _workItems = State(initialValue: WorkItemModel(
            github: github,
            cache: FileWorkItemCache()
        ))
        _worktrees = State(initialValue: WorktreeModel(git: git, store: UserDefaultsWorktreeStore()))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .environment(repositories)
                .environment(workItems)
                .environment(worktrees)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
