import Domain
import Testing

@Test func englishUsesTheSourceString() {
    #expect(I18n.translate(.en, "Language") == "Language")
}

@Test func japaneseUsesTheTranslationTable() {
    #expect(I18n.translate(.ja, "Language") == "言語")
    #expect(I18n.translate(.ja, "Appearance") == "外観")
}

@Test func unknownJapaneseKeyFallsBackToEnglish() {
    #expect(I18n.translate(.ja, "A string with no translation") == "A string with no translation")
}

@Test func variablesAreReplaced() {
    let result = I18n.translate(.en, "{{count}} open", ["count": 3])
    #expect(result == "3 open")
}

@Test func insertedVariablesAreNotTranslatedAgain() {
    let result = I18n.translate(.en, "{{a}} {{b}}", ["a": "{{b}}", "b": "second"])
    #expect(result == "{{b}} second")
}
