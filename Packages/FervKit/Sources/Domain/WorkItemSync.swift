import Foundation

/// Why the last sync of a repository failed.
public enum WorkItemSyncFailure: Codable, Equatable, Sendable {
    /// The network or GitHub could not be reached. Cached content stays readable.
    case offline
    /// GitHub's API limit was reached. Automatic sync waits until `until`.
    case rateLimited(until: Date)
    case notInstalled
    case unauthorized
    case notFound
    case failed(String)
}

/// The persisted sync metadata for one repository.
public struct WorkItemSyncState: Codable, Equatable, Sendable {
    public var lastSyncedAt: Date?
    public var lastFailure: WorkItemSyncFailure?

    public init(lastSyncedAt: Date? = nil, lastFailure: WorkItemSyncFailure? = nil) {
        self.lastSyncedAt = lastSyncedAt
        self.lastFailure = lastFailure
    }
}

/// Stores the cached work items and sync metadata across launches.
public protocol WorkItemCache {
    func loadSummaries(for repository: String) -> [WorkItemSummary]
    func saveSummaries(_ summaries: [WorkItemSummary], for repository: String)
    func loadDetail(_ id: WorkItemID) -> WorkItemDetail?
    func saveDetail(_ detail: WorkItemDetail)
    func loadSyncState(for repository: String) -> WorkItemSyncState
    func saveSyncState(_ state: WorkItemSyncState, for repository: String)
    func loadRateLimitReset() -> Date?
    func saveRateLimitReset(_ date: Date?)
}
