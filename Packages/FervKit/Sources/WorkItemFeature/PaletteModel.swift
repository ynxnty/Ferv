import Domain
import Foundation
import Observation

/// Where the command palette can go.
public enum PaletteDestination: Equatable, Sendable, Identifiable {
    public enum Screen: String, CaseIterable, Sendable {
        case splitList
        case board
        case settings

        /// English source string, translated by the UI.
        var title: String {
            switch self {
            case .splitList: return "Split List"
            case .board: return "Board"
            case .settings: return "Settings"
            }
        }
    }

    case screen(Screen)
    case repository(Repository)
    case item(WorkItemSummary, in: Repository)

    public var id: String {
        switch self {
        case .screen(let screen): return "screen \(screen.rawValue)"
        case .repository(let repository): return "repository \(repository.id)"
        case .item(let item, let repository): return "item \(repository.id) \(item.id.number)"
        }
    }
}

/// Searches screens, repositories, and the cached items of every registered repository.
@MainActor
@Observable
public final class PaletteModel {
    public var query = "" {
        didSet { if query != oldValue { search() } }
    }
    public private(set) var results: [PaletteDestination] = []
    public private(set) var selection = 0

    private let language: Language
    private let repositories: [Repository]
    private let items: [(item: WorkItemSummary, repository: Repository)]

    private static let itemLimit = 20

    init(repositories: [Repository], language: Language, cache: any WorkItemCache) {
        self.repositories = repositories
        self.language = language
        // Read once, so that typing does not wait for files.
        items = repositories.flatMap { repository in
            cache.loadSummaries(for: repository.fullName).map { ($0, repository) }
        }.sorted { ($0.0.state.isOpen ? 1 : 0, $0.0.updatedAt) > ($1.0.state.isOpen ? 1 : 0, $1.0.updatedAt) }
        search()
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    public var selected: PaletteDestination? { results.indices.contains(selection) ? results[selection] : nil }

    /// Moves the selection, continuing at the other end.
    public func move(by offset: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + offset + results.count) % results.count
    }

    public func select(_ destination: PaletteDestination) {
        if let index = results.firstIndex(of: destination) { selection = index }
    }

    private func search() {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = { (text: String) in query.isEmpty || text.localizedCaseInsensitiveContains(query) }

        // Screens can be found in either language.
        let screens = PaletteDestination.Screen.allCases.filter { matches($0.title) || matches(translate($0.title)) }
        let foundItems = items.filter { $0.item.matches(query: query) || (!query.hasPrefix("#") && matches($0.repository.fullName)) }
        // Whoever types a number means that item.
        let number = Int(query.hasPrefix("#") ? String(query.dropFirst()) : query)
        let exact = foundItems.filter { $0.item.id.number == number }
        let others = foundItems.filter { $0.item.id.number != number }

        let itemResults = (exact + others).prefix(Self.itemLimit).map { PaletteDestination.item($0.item, in: $0.repository) }
        let places = screens.map(PaletteDestination.screen) + repositories.filter { matches($0.fullName) }.map(PaletteDestination.repository)
        results = exact.isEmpty ? places + itemResults : itemResults + places
        selection = 0
    }
}
