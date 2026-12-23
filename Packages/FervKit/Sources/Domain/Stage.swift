import Foundation

/// How far an open issue or pull request has come. See GLOSSARY.md.
public enum Stage: String, Codable, CaseIterable, Sendable, Identifiable {
    case triage
    case inReview
    case changesRequested
    case ready

    public var id: String { rawValue }

    /// English source string, translated by the UI.
    public var title: String {
        switch self {
        case .triage: return "Open / Triage"
        case .inReview: return "In Review"
        case .changesRequested: return "Changes Requested"
        case .ready: return "Ready to Merge"
        }
    }

    /// The stage of a pull request follows from its reviews and cannot be chosen (BOARD-4).
    public init(reviews: [WorkItemReviewVerdict]) {
        if reviews.contains(.changesRequested) {
            self = .changesRequested
        } else if reviews.contains(.approved) {
            self = .ready
        } else if reviews.contains(.pending) {
            self = .inReview
        } else {
            self = .triage
        }
    }
}

/// Stores the stages chosen for issues. They exist only in Ferv (ADR 0003).
public protocol StageStore {
    func load() -> [WorkItemID: Stage]
    func save(_ stages: [WorkItemID: Stage])
}

public enum RelativeTime {
    /// A short time such as "2 hours ago".
    public static func text(for date: Date, now: Date, language: Language) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: language.rawValue)
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}
