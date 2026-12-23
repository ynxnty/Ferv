import Domain
import SettingsFeature
import Testing

private final class InMemorySettingsRepository: SettingsRepository {
    var saved: Settings
    private(set) var saveCount = 0

    init(saved: Settings = Settings()) {
        self.saved = saved
    }

    func load() -> Settings { saved }

    func save(_ settings: Settings) {
        saved = settings
        saveCount += 1
    }
}

@MainActor
@Test func modelLoadsPersistedSettings() {
    let repository = InMemorySettingsRepository(saved: Settings(language: .ja, appearance: .dark))

    let model = SettingsModel(repository: repository)

    #expect(model.settings.language == .ja)
    #expect(model.settings.appearance == .dark)
}

@MainActor
@Test func changingLanguageUpdatesTranslationsAndSaves() {
    let repository = InMemorySettingsRepository()
    let model = SettingsModel(repository: repository)

    model.setLanguage(.ja)

    #expect(model.settings.language == .ja)
    #expect(model.translate("Language") == "言語")
    #expect(repository.saved.language == .ja)
    #expect(repository.saveCount == 1)
}

@MainActor
@Test func changingAppearanceIsRestoredAfterRelaunch() {
    let repository = InMemorySettingsRepository()
    let model = SettingsModel(repository: repository)

    model.toggleAppearance()
    #expect(model.settings.appearance == .dark)

    let relaunched = SettingsModel(repository: repository)
    #expect(relaunched.settings.appearance == .dark)
}
