import AgentClient
import DesignSystem
import GitHubClient
import Persistence
import SettingsFeature
import SwiftUI

@main
struct FervApp: App {
    @State private var settings: SettingsModel

    init() {
        _settings = State(initialValue: SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: AgentClient(),
            github: GitHubClient()
        ))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
