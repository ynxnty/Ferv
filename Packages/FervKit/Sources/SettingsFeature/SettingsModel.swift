import Domain
import Observation

/// Holds the user's settings and saves every change as soon as it is made.
@MainActor
@Observable
public final class SettingsModel {
    public private(set) var settings: Settings
    private let repository: any SettingsRepository

    public init(repository: any SettingsRepository) {
        self.repository = repository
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
}
