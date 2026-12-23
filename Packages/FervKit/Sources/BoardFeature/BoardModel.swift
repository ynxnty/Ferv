import Domain
import Foundation
import Observation

/// Sorts open items into stages and narrows them by label and text.
@MainActor
@Observable
public final class BoardModel {
    public var language: Language
    public var query = ""
    /// Ignored while the displayed repository has no such label.
    public var label: String?
    private var issueStages: [WorkItemID: Stage]

    private let store: any StageStore
    private let now: @Sendable () -> Date

    public init(store: any StageStore, language: Language = .en, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.language = language
        self.now = now
        issueStages = store.load()
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    func relativeTime(_ date: Date) -> String { RelativeTime.text(for: date, now: now(), language: language) }

    public func stage(of item: WorkItemSummary) -> Stage {
        item.kind == .pullRequest ? Stage(reviews: item.reviewers.map(\.verdict)) : (issueStages[key(item.id)] ?? .triage)
    }

    public func setStage(_ stage: Stage, forIssue id: WorkItemID) {
        issueStages[key(id)] = stage == .triage ? nil : stage
        store.save(issueStages)
    }

    /// The labels of the open items on the board, the most common ones first.
    public func labels(in items: [WorkItemSummary], kind: WorkItemKind) -> [String] {
        let names = items.filter { $0.kind == kind && $0.state.isOpen }.flatMap(\.labels).map(\.name)
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }

    /// The open items of one kind that match the label and the text.
    public func visibleItems(in items: [WorkItemSummary], kind: WorkItemKind) -> [WorkItemSummary] {
        let label = label.flatMap { labels(in: items, kind: kind).contains($0) ? $0 : nil }
        return WorkItemFilter(kind: kind, state: .open, query: query).apply(to: items).filter { item in
            label == nil || item.labels.contains { $0.name == label }
        }
    }

    /// Repository names are not case-sensitive.
    private func key(_ id: WorkItemID) -> WorkItemID {
        WorkItemID(repository: id.repository.lowercased(), number: id.number)
    }
}
