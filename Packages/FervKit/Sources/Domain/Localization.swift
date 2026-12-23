import Foundation

/// English source strings are the keys; `ja.json` is carried over from the Prototype.
public enum I18n {
    public static let japanese: [String: String] = {
        guard let url = Bundle.module.url(forResource: "ja", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return dict
    }()

    public static func translate(_ language: Language, _ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        let translated = language == .ja ? (japanese[text] ?? text) : text
        return TemplateRenderer.render(translated, values: vars.mapValues(\.description))
    }
}
