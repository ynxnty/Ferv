import Foundation

/// Encodes and decodes one JSON value in `UserDefaults`.
struct UserDefaultsJSONStore<Value: Codable> {
    let defaults: UserDefaults
    let key: String

    func load(fallback: Value) -> Value {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Value.self, from: data)
        else { return fallback }
        return value
    }

    func save(_ value: Value) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
