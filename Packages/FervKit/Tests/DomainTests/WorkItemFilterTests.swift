import Domain
import Foundation
import Testing

private func item(
    _ number: Int, _ title: String = "Item", kind: WorkItemKind = .issue, state: WorkItemState = .open,
    author: String = "alice", labels: [String] = []
) -> WorkItemSummary {
    WorkItemSummary(
        id: WorkItemID(repository: "acme/web", number: number), kind: kind, title: title, state: state,
        author: author, labels: labels.map { WorkItemLabel(name: $0) }, updatedAt: Date(timeIntervalSince1970: 0)
    )
}

private let items = [
    item(1, "Crash on launch", labels: ["bug"]),
    item(2, "Dark mode", state: .closed, author: "Bob"),
    item(12, "Fix crash", kind: .pullRequest, state: .merged),
    item(13, "Abandoned", kind: .pullRequest, state: .closed),
    item(14, "Release 12", kind: .pullRequest),
]

private func numbers(_ kind: WorkItemKind, _ state: WorkItemStateFilter, _ query: String = "") -> [Int] {
    WorkItemFilter(kind: kind, state: state, query: query).apply(to: items).map(\.id.number)
}

@Test func issuesAndPullRequestsAreListedSeparately() {
    #expect(numbers(.issue, .all) == [1, 2])
    #expect(numbers(.pullRequest, .all) == [12, 13, 14])
}

@Test func closedIncludesMergedPullRequests() {
    #expect(numbers(.pullRequest, .open) == [14])
    #expect(numbers(.pullRequest, .closed) == [12, 13])
    #expect(numbers(.issue, .closed) == [2])
}

@Test func searchMatchesTitleNumberAuthorAndLabel() {
    #expect(numbers(.issue, .all, "CRASH") == [1])
    #expect(numbers(.issue, .all, "bob") == [2])
    #expect(numbers(.issue, .all, " bug ") == [1])
    #expect(numbers(.issue, .all, "nothing") == [])
}

@Test func hashSearchesOnlyByNumber() {
    #expect(numbers(.pullRequest, .all, "#12") == [12])
    #expect(numbers(.pullRequest, .all, "12") == [12, 14])
}
