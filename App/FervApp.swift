import DesignSystem
import Persistence
import SettingsFeature
import SwiftUI

@main
struct FervApp: App {
    @State private var settings: SettingsModel

    init() {
        _settings = State(initialValue: SettingsModel(repository: UserDefaultsSettingsRepository()))
    }

    var body: some Scene {
        WindowGroup("Ferv") {
            FervRootView()
                .environment(settings)
                .preferredColorScheme(settings.settings.appearance.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
