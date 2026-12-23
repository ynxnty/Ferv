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
    public var templates: [Language: [PromptTemplate]]
    public var repositoryInstructions: [String: String]

    public init(
        language: Language = .en,
        appearance: Appearance = .light,
        cliProfile: CLIProfile = .devinCLI,
        templates: [Language: [PromptTemplate]] = DefaultPromptTemplates.templatesByLanguage,
        repositoryInstructions: [String: String] = [:]
    ) {
        self.language = language
        self.appearance = appearance
        self.cliProfile = cliProfile
        self.templates = templates
        self.repositoryInstructions = repositoryInstructions
    }

    private enum CodingKeys: String, CodingKey {
        case language, appearance, cliProfile, templates, repositoryInstructions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decodeIfPresent(Language.self, forKey: .language) ?? .en
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .light
        cliProfile = try container.decodeIfPresent(CLIProfile.self, forKey: .cliProfile) ?? .devinCLI
        templates = try container.decodeIfPresent([Language: [PromptTemplate]].self, forKey: .templates)
            ?? DefaultPromptTemplates.templatesByLanguage
        repositoryInstructions = try container.decodeIfPresent([String: String].self, forKey: .repositoryInstructions) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(language, forKey: .language)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(cliProfile, forKey: .cliProfile)
        try container.encode(templates, forKey: .templates)
        try container.encode(repositoryInstructions, forKey: .repositoryInstructions)
    }

    public func templates(for language: Language) -> [PromptTemplate] {
        templates[language] ?? DefaultPromptTemplates.templates(for: language)
    }

    /// Every language's templates, filling in defaults where none were saved.
    public func resolvedTemplates() -> [Language: [PromptTemplate]] {
        Dictionary(uniqueKeysWithValues: Language.allCases.map { ($0, templates(for: $0)) })
    }

    public func additionalInstructions(for repository: String) -> String {
        repositoryInstructions[repository] ?? ""
    }
}

/// Stores and restores the user's settings.
public protocol SettingsRepository {
    func load() -> Settings
    func save(_ settings: Settings)
}
