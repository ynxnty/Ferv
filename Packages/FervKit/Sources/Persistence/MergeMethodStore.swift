import Domain
import Foundation

/// Persists the merge method of each repository in `UserDefaults`.
public struct UserDefaultsMergeMethodStore: MergeMethodStore {
    private let storage: UserDefaultsJSONStore<[String: MergeMethod]>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.mergeMethods") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func method(for repository: String) -> MergeMethod? {
        storage.load(fallback: [:])[repository.lowercased()]
    }

    public func save(_ method: MergeMethod, for repository: String) {
        var methods = storage.load(fallback: [:])
        methods[repository.lowercased()] = method
        storage.save(methods)
    }
}
