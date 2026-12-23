import Domain
import Foundation
import Testing
@testable import WorkItemFeature

private struct FixedCache: WorkItemCache {
    var summaries: [String: [WorkItemSummary]]
    func loadSummaries(for repository: String) -> [WorkItemSummary] { summaries[repository] ?? [] }
    func saveSummaries(_ summaries: [WorkItemSummary], for repository: String) {}
    func loadDetail(_ id: WorkItemID) -> WorkItemDetail? { nil }
    func saveDetail(_ detail: WorkItemDetail) {}
    func loadSyncState(for repository: String) -> WorkItemSyncState { WorkItemSyncState() }
    func saveSyncState(_ state: WorkItemSyncState, for repository: String) {}
    func loadRateLimitReset() -> Date? { nil }
    func saveRateLimitReset(_ date: Date?) {}
}

private let web = Repository(fullName: "acme/web", localPath: "/web")
private let api = Repository(fullName: "acme/api", localPath: "/api")

private func item(
    _ repository: Repository, _ number: Int, _ title: String, updated: Double, state: WorkItemState = .open
) -> WorkItemSummary {
    WorkItemSummary(
        id: WorkItemID(repository: repository.fullName, number: number), kind: .issue, title: title, state: state,
        author: "alice", updatedAt: Date(timeIntervalSince1970: updated)
    )
}

@MainActor
private func makeModel(_ language: Language = .en) -> PaletteModel {
    PaletteModel(repositories: [web, api], language: language, cache: FixedCache(summaries: [
        "acme/web": [item(web, 1, "Crash", updated: 10), item(web, 12, "Closed crash", updated: 99, state: .closed)],
        "acme/api": [item(api, 1, "Timeout", updated: 20), item(api, 120, "Crash in API", updated: 5)],
    ]))
}

@MainActor
private func titles(_ model: PaletteModel) -> [String] {
    model.results.map {
        switch $0 {
        case .screen(let screen): return screen.title
        case .repository(let repository): return repository.fullName
        case .item(let item, _): return item.title
        }
    }
}

@MainActor
@Test func everyRegisteredRepositoryIsSearched() {
    let model = makeModel()
    #expect(titles(model) == [
        "Split List", "Board", "Settings", "acme/web", "acme/api", "Timeout", "Crash", "Crash in API", "Closed crash",
    ])
    model.query = " crash "
    #expect(titles(model) == ["Crash", "Crash in API", "Closed crash"])
    model.query = "acme/api"
    #expect(titles(model) == ["acme/api", "Timeout", "Crash in API"])
    model.query = "nothing"
    #expect(model.results.isEmpty && model.selected == nil)
}

@MainActor
@Test func aNumberFindsThatItemFirst() {
    let model = makeModel()
    model.query = "#12"
    #expect(titles(model) == ["Closed crash", "Crash in API"])
    // The same number exists in both repositories.
    model.query = "1"
    #expect(model.results.prefix(2) == [
        .item(item(api, 1, "Timeout", updated: 20), in: api), .item(item(web, 1, "Crash", updated: 10), in: web),
    ])
}

@MainActor
@Test func screensAreFoundInBothLanguages() {
    let model = makeModel(.ja)
    model.query = "ボード"
    #expect(model.results == [.screen(.board)])
    model.query = "board"
    #expect(model.results == [.screen(.board)])
}

@MainActor
@Test func theSelectionMovesWithTheKeyboard() {
    let model = makeModel()
    model.query = "crash"
    model.move(by: 1)
    model.move(by: 1)
    #expect(titles(model)[model.selection] == "Closed crash")
    model.move(by: 1)
    #expect(model.selection == 0)
    model.move(by: -1)
    #expect(model.selection == 2)
    // New results start at the top again.
    model.query = "timeout"
    #expect(model.selected == .item(item(api, 1, "Timeout", updated: 20), in: api))
}
