/// The language the interface is shown in.
public enum Language: String, CaseIterable, Codable, Sendable, Identifiable {
    case en
    case ja

    public var id: String { rawValue }
}

/// The light or dark appearance of the interface.
public enum Appearance: String, CaseIterable, Codable, Sendable, Identifiable {
    case light
    case dark

    public var id: String { rawValue }
}

/// User preferences that survive across launches.
public struct Settings: Codable, Equatable, Sendable {
    public var language: Language
    public var appearance: Appearance

    public init(language: Language = .en, appearance: Appearance = .light) {
        self.language = language
        self.appearance = appearance
    }
}

/// Stores and restores the user's settings.
public protocol SettingsRepository {
    func load() -> Settings
    func save(_ settings: Settings)
}
