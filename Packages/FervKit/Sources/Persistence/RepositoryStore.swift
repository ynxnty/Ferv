import Domain
import Foundation

/// Persists registered repositories as JSON in `UserDefaults`.
public struct UserDefaultsRepositoryStore: RepositoryStore {
    private let storage: UserDefaultsJSONStore<RepositoryRegistry>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.repositories") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> RepositoryRegistry {
        storage.load(fallback: RepositoryRegistry())
    }

    public func save(_ registry: RepositoryRegistry) {
        storage.save(registry)
    }
}
