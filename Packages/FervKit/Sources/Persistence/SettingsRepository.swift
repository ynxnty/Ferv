import Domain
import Foundation

/// Persists settings as JSON in `UserDefaults`.
public struct UserDefaultsSettingsRepository: SettingsRepository {
    private let storage: UserDefaultsJSONStore<Settings>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.settings") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> Settings {
        storage.load(fallback: Settings())
    }

    public func save(_ settings: Settings) {
        storage.save(settings)
    }
}
