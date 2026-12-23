import Domain
import Foundation

/// Caches work items and sync metadata as JSON files. Pull request diffs are too large for `UserDefaults`.
public struct FileWorkItemCache: WorkItemCache {
    private let directory: URL

    public init(directory: URL = Self.defaultDirectory) {
        self.directory = directory
    }

    public static var defaultDirectory: URL {
        URL.cachesDirectory.appending(path: "Ferv/WorkItems", directoryHint: .isDirectory)
    }

    public func loadSummaries(for repository: String) -> [WorkItemSummary] {
        load(at: folder(repository).appending(path: "summaries.json")) ?? []
    }

    public func saveSummaries(_ summaries: [WorkItemSummary], for repository: String) {
        save(summaries, at: folder(repository).appending(path: "summaries.json"))
    }

    public func loadDetail(_ id: WorkItemID) -> WorkItemDetail? {
        load(at: detailFile(id))
    }

    public func saveDetail(_ detail: WorkItemDetail) {
        save(detail, at: detailFile(detail.id))
    }

    public func loadSyncState(for repository: String) -> WorkItemSyncState {
        load(at: folder(repository).appending(path: "sync.json")) ?? WorkItemSyncState()
    }

    public func saveSyncState(_ state: WorkItemSyncState, for repository: String) {
        save(state, at: folder(repository).appending(path: "sync.json"))
    }

    public func loadRateLimitReset() -> Date? {
        load(at: rateLimitFile)
    }

    public func saveRateLimitReset(_ date: Date?) {
        if let date {
            save(date, at: rateLimitFile)
        } else {
            try? FileManager.default.removeItem(at: rateLimitFile)
        }
    }

    private var rateLimitFile: URL { directory.appending(path: "rate-limit.json") }

    private func detailFile(_ id: WorkItemID) -> URL {
        folder(id.repository).appending(path: "detail-\(id.number).json")
    }

    /// `owner/name` maps to two folders, so repositories never share files.
    private func folder(_ repository: String) -> URL {
        directory.appending(path: "repositories").appending(path: repository.lowercased())
    }

    private func load<Value: Decodable>(at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func save(_ value: some Encodable, at url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
