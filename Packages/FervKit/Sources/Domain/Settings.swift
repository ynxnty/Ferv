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
    public var cliProfile: CLIProfile

    public init(
        language: Language = .en,
        appearance: Appearance = .light,
        cliProfile: CLIProfile = .devinCLI
    ) {
        self.language = language
        self.appearance = appearance
        self.cliProfile = cliProfile
    }

    private enum CodingKeys: String, CodingKey {
        case language, appearance, cliProfile
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decodeIfPresent(Language.self, forKey: .language) ?? .en
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .light
        cliProfile = try container.decodeIfPresent(CLIProfile.self, forKey: .cliProfile) ?? .devinCLI
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(language, forKey: .language)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(cliProfile, forKey: .cliProfile)
    }
}

/// Stores and restores the user's settings.
public protocol SettingsRepository {
    func load() -> Settings
    func save(_ settings: Settings)
}
