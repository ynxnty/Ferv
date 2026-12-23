import BoardFeature
import Domain
import Foundation
import Testing

private final class InMemoryStageStore: StageStore {
    var stages: [WorkItemID: Stage] = [:]
    func load() -> [WorkItemID: Stage] { stages }
    func save(_ stages: [WorkItemID: Stage]) { self.stages = stages }
}

private func item(
    _ number: Int, _ title: String = "Item", kind: WorkItemKind = .issue, state: WorkItemState = .open, labels: [String] = [],
    repository: String = "acme/web", reviews: [WorkItemReviewVerdict] = []
) -> WorkItemSummary {
    WorkItemSummary(
        id: WorkItemID(repository: repository, number: number), kind: kind, title: title, state: state, author: "alice",
        labels: labels.map { WorkItemLabel(name: $0) }, updatedAt: Date(timeIntervalSince1970: 0),
        reviewers: reviews.enumerated().map { WorkItemReviewer(login: "r\($0.offset)", verdict: $0.element) }
    )
}

@Test func theStageOfAPullRequestFollowsItsReviews() {
    #expect(Stage(reviews: []) == .triage)
    #expect(Stage(reviews: [.commented]) == .triage)
    #expect(Stage(reviews: [.pending]) == .inReview)
    #expect(Stage(reviews: [.pending, .approved]) == .ready)
    #expect(Stage(reviews: [.approved, .changesRequested, .pending]) == .changesRequested)
}

@MainActor
@Test func theStageOfAnIssueIsChosenAndRemembered() {
    let store = InMemoryStageStore()
    let model = BoardModel(store: store)
    #expect(model.stage(of: item(4)) == .triage)
    model.setStage(.inReview, forIssue: item(4).id)

    let restarted = BoardModel(store: store)
    #expect(restarted.stage(of: item(4)) == .inReview)
    #expect(restarted.stage(of: item(4, repository: "Acme/Web")) == .inReview)
    #expect(restarted.stage(of: item(4, repository: "acme/api")) == .triage)
    // A pull request never takes a stored stage.
    #expect(restarted.stage(of: item(4, kind: .pullRequest)) == .triage)
}

@MainActor
@Test func theBoardShowsOpenItemsMatchingTheLabelAndText() {
    let model = BoardModel(store: InMemoryStageStore())
    let items = [
        item(1, "Crash", labels: ["bug", "ui"]), item(2, "Slow list", labels: ["bug"]), item(3, "Closed", state: .closed, labels: ["old"]),
        item(4, "Pull", kind: .pullRequest, labels: ["infra"]),
    ]
    let numbers = { model.visibleItems(in: items, kind: .issue).map(\.id.number) }
    #expect(model.labels(in: items, kind: .issue) == ["bug", "ui"])
    #expect(numbers() == [1, 2])
    model.label = "ui"
    #expect(numbers() == [1])
    model.label = "bug"
    model.query = "slow"
    #expect(numbers() == [2])
    // The label of another repository does not hide everything.
    model.query = ""
    model.label = "elsewhere"
    #expect(numbers() == [1, 2])
}
