import AgentClient
import DesignSystem
import GitClient
import GitHubClient
import Persistence
import RepositoryFeature
import SettingsFeature
import SwiftUI

@main
struct FervApp: App {
    @State private var settings: SettingsModel
    @State private var repositories: RepositoryModel

    init() {
        let github = GitHubClient()
        let settings = SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: AgentClient(),
            github: github
        )
        _settings = State(initialValue: settings)
        _repositories = State(initialValue: RepositoryModel(
            store: UserDefaultsRepositoryStore(),
            git: GitClient(),
            github: github,
            language: settings.settings.language
        ))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .environment(repositories)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
