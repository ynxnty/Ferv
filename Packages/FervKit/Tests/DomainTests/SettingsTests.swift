import Domain
import Foundation
import Testing

@Test func decodingSettingsWithoutCLIProfileUsesTheDefault() throws {
    let data = Data(#"{"language":"ja","appearance":"dark"}"#.utf8)

    let settings = try JSONDecoder().decode(Settings.self, from: data)

    #expect(settings.language == .ja)
    #expect(settings.appearance == .dark)
    #expect(settings.cliProfile == .devinCLI)
    #expect(settings.templates == DefaultPromptTemplates.templatesByLanguage)
    #expect(settings.repositoryInstructions.isEmpty)
}

@Test func settingsRoundTripIncludesCLIProfile() throws {
    let profile = CLIProfile(
        id: "custom",
        name: "Custom",
        binary: "/opt/bin/devin",
        model: "swe-3",
        argsTemplate: "--model {{model}}",
        permissionMode: .autonomous,
        enabled: false
    )
    var templates = DefaultPromptTemplates.templatesByLanguage
    templates[.ja]?[0].body = "カスタム本文 {{id}}"
    let settings = Settings(
        language: .ja,
        appearance: .dark,
        cliProfile: profile,
        templates: templates,
        repositoryInstructions: ["acme/web": "Use tabs."]
    )

    let data = try JSONEncoder().encode(settings)
    let decoded = try JSONDecoder().decode(Settings.self, from: data)

    #expect(decoded == settings)
}
