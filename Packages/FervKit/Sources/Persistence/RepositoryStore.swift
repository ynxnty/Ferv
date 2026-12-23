import Domain
import Foundation

/// Persists registered repositories as JSON in `UserDefaults`.
public struct UserDefaultsRepositoryStore: RepositoryStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "ferv.repositories") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> RepositoryRegistry {
        guard let data = defaults.data(forKey: key),
              let registry = try? JSONDecoder().decode(RepositoryRegistry.self, from: data)
        else { return RepositoryRegistry() }
        return registry
    }

    public func save(_ registry: RepositoryRegistry) {
        guard let data = try? JSONEncoder().encode(registry) else { return }
        defaults.set(data, forKey: key)
    }
}
