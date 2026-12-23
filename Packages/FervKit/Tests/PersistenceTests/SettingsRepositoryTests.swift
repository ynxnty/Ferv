import Domain
import Foundation
import Persistence
import Testing

private func makeDefaults() -> (UserDefaults, String) {
    let suite = "ferv.tests.\(UUID().uuidString)"
    return (UserDefaults(suiteName: suite)!, suite)
}

@Test func settingsSurviveARoundTrip() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let repository = UserDefaultsSettingsRepository(defaults: defaults)
    let settings = Settings(language: .ja, appearance: .dark)
    repository.save(settings)

    #expect(UserDefaultsSettingsRepository(defaults: defaults).load() == settings)
}

@Test func missingSettingsUseDefaults() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(UserDefaultsSettingsRepository(defaults: defaults).load() == Settings())
}

@Test func corruptSettingsUseDefaults() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    defaults.set(Data("not json".utf8), forKey: "ferv.settings")
    #expect(UserDefaultsSettingsRepository(defaults: defaults).load() == Settings())
}
