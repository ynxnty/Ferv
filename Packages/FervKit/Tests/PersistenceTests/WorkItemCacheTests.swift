import Domain
import Foundation
import Persistence
import Testing

private func makeDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "ferv-work-item-cache-tests-\(UUID().uuidString)")
}

@Test func summariesRoundTripPerRepository() {
    let directory = makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = FileWorkItemCache(directory: directory)
    let summary = WorkItemSummary(
        id: WorkItemID(repository: "acme/web", number: 3),
        kind: .issue,
        title: "Bug",
        state: .open,
        author: "alice",
        labels: [WorkItemLabel(name: "bug", color: "ff0000")],
        updatedAt: Date(timeIntervalSince1970: 100),
        commentCount: 2
    )

    cache.saveSummaries([summary], for: "acme/web")

    #expect(cache.loadSummaries(for: "Acme/Web") == [summary])
    #expect(cache.loadSummaries(for: "acme/api").isEmpty)
}

@Test func corruptSummaryCacheFallsBackToEmpty() throws {
    let directory = makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let folder = directory.appending(path: "repositories/acme/web")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: folder.appending(path: "summaries.json"))

    let cache = FileWorkItemCache(directory: directory)

    #expect(cache.loadSummaries(for: "acme/web").isEmpty)
}

@Test func detailsAreCachedByRepositoryAndNumber() {
    let directory = makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = FileWorkItemCache(directory: directory)
    let webDetail = WorkItemDetail(
        id: WorkItemID(repository: "acme/web", number: 7),
        kind: .pullRequest,
        title: "Web PR",
        state: .open,
        author: "alice",
        createdAt: Date(timeIntervalSince1970: 1),
        updatedAt: Date(timeIntervalSince1970: 2),
        sourceBranch: "fix/a",
        targetBranch: "main"
    )
    let apiDetail = WorkItemDetail(
        id: WorkItemID(repository: "acme/api", number: 7),
        kind: .issue,
        title: "API Issue",
        state: .closed,
        author: "bob",
        createdAt: Date(timeIntervalSince1970: 3),
        updatedAt: Date(timeIntervalSince1970: 4)
    )

    cache.saveDetail(webDetail)
    cache.saveDetail(apiDetail)

    #expect(cache.loadDetail(WorkItemID(repository: "acme/web", number: 7)) == webDetail)
    #expect(cache.loadDetail(WorkItemID(repository: "acme/api", number: 7)) == apiDetail)
    #expect(cache.loadDetail(WorkItemID(repository: "acme/other", number: 7)) == nil)
}

@Test func syncStateAndRateLimitResetRoundTrip() {
    let directory = makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = FileWorkItemCache(directory: directory)
    let state = WorkItemSyncState(
        lastSyncedAt: Date(timeIntervalSince1970: 500),
        lastFailure: .rateLimited(until: Date(timeIntervalSince1970: 600))
    )

    cache.saveSyncState(state, for: "acme/web")
    cache.saveRateLimitReset(Date(timeIntervalSince1970: 600))

    #expect(cache.loadSyncState(for: "acme/web") == state)
    #expect(cache.loadRateLimitReset() == Date(timeIntervalSince1970: 600))

    cache.saveRateLimitReset(nil)
    #expect(cache.loadRateLimitReset() == nil)
}
