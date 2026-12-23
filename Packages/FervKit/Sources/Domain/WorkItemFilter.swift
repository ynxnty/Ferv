import Foundation

public enum WorkItemStateFilter: Hashable, Sendable {
    case open
    /// Closed items, including merged pull requests.
    case closed
    case all

    public func matches(_ state: WorkItemState) -> Bool {
        switch self {
        case .open: return state.isOpen
        case .closed: return !state.isOpen
        case .all: return true
        }
    }
}

/// Narrows work items by kind, state, and a search text.
public struct WorkItemFilter: Equatable, Sendable {
    public var kind: WorkItemKind
    public var state: WorkItemStateFilter
    public var query: String

    public init(kind: WorkItemKind = .issue, state: WorkItemStateFilter = .open, query: String = "") {
        self.kind = kind
        self.state = state
        self.query = query
    }

    public func apply(to items: [WorkItemSummary]) -> [WorkItemSummary] {
        items.filter { $0.kind == kind && state.matches($0.state) && $0.matches(query: query) }
    }
}

public extension WorkItemSummary {
    /// Matches the title, number, author, or a label. `#12` matches only by number.
    func matches(query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return true }
        if query.hasPrefix("#") { return "#\(id.number)".hasPrefix(query) }
        return ([title, author, String(id.number)] + labels.map(\.name))
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}
