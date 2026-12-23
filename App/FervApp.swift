import AgentClient
import DesignSystem
import GitClient
import GitHubClient
import Persistence
import RepositoryFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

@main
struct FervApp: App {
    @State private var settings: SettingsModel
    @State private var repositories: RepositoryModel
    @State private var workItems: WorkItemModel

    init() {
        let github = GitHubClient()
        _settings = State(initialValue: SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: AgentClient(),
            github: github
        ))
        _repositories = State(initialValue: RepositoryModel(
            store: UserDefaultsRepositoryStore(),
            git: GitClient(),
            github: github
        ))
        _workItems = State(initialValue: WorkItemModel(
            github: github,
            cache: UserDefaultsWorkItemCache()
        ))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .environment(repositories)
                .environment(workItems)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
