import Domain
import Foundation

/// Persists cached work items and sync metadata as JSON in `UserDefaults`.
public struct UserDefaultsWorkItemCache: WorkItemCache {
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "ferv.workItems") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func loadSummaries(for repository: String) -> [WorkItemSummary] {
        store([WorkItemSummary].self, key: summariesKey(repository)).load(fallback: [])
    }

    public func saveSummaries(_ summaries: [WorkItemSummary], for repository: String) {
        store([WorkItemSummary].self, key: summariesKey(repository)).save(summaries)
    }

    public func loadDetail(_ id: WorkItemID) -> WorkItemDetail? {
        loadOptional(WorkItemDetail.self, key: detailKey(id))
    }

    public func saveDetail(_ detail: WorkItemDetail) {
        store(WorkItemDetail.self, key: detailKey(detail.id)).save(detail)
    }

    public func loadSyncState(for repository: String) -> WorkItemSyncState {
        store(WorkItemSyncState.self, key: syncKey(repository)).load(fallback: WorkItemSyncState())
    }

    public func saveSyncState(_ state: WorkItemSyncState, for repository: String) {
        store(WorkItemSyncState.self, key: syncKey(repository)).save(state)
    }

    public func loadRateLimitReset() -> Date? {
        loadOptional(Date.self, key: "\(prefix).rateLimitReset")
    }

    public func saveRateLimitReset(_ date: Date?) {
        let storage = store(Date.self, key: "\(prefix).rateLimitReset")
        if let date {
            storage.save(date)
        } else {
            defaults.removeObject(forKey: "\(prefix).rateLimitReset")
        }
    }

    private func store<Value: Codable>(_ type: Value.Type, key: String) -> UserDefaultsJSONStore<Value> {
        UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    private func loadOptional<Value: Codable>(_ type: Value.Type, key: String) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func summariesKey(_ repository: String) -> String {
        "\(prefix).summaries.\(repository.lowercased())"
    }

    private func detailKey(_ id: WorkItemID) -> String {
        "\(prefix).detail.\(id.repository.lowercased()).\(id.number)"
    }

    private func syncKey(_ repository: String) -> String {
        "\(prefix).sync.\(repository.lowercased())"
    }
}
