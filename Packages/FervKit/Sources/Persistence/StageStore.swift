import Domain
import Foundation

/// Persists the stages of issues as JSON in `UserDefaults`.
public struct UserDefaultsStageStore: StageStore {
    private struct Entry: Codable {
        let id: WorkItemID
        let stage: Stage
    }

    private let storage: UserDefaultsJSONStore<[Entry]>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.stages") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> [WorkItemID: Stage] {
        Dictionary(storage.load(fallback: []).map { ($0.id, $0.stage) }, uniquingKeysWith: { first, _ in first })
    }

    public func save(_ stages: [WorkItemID: Stage]) {
        storage.save(stages.map { Entry(id: $0.key, stage: $0.value) })
    }
}
