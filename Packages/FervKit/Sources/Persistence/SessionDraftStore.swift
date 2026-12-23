import Domain
import Foundation

/// Persists Session drafts as JSON in `UserDefaults`.
public struct UserDefaultsSessionDraftStore: SessionDraftStore {
    private let storage: UserDefaultsJSONStore<[SessionDraft]>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.sessionDrafts") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> [SessionDraft] {
        storage.load(fallback: [])
    }

    public func save(_ drafts: [SessionDraft]) {
        storage.save(drafts)
    }
}

/// Persists launched Sessions as JSON in `UserDefaults`.
public struct UserDefaultsSessionRecordStore: SessionRecordStore {
    private let storage: UserDefaultsJSONStore<[SessionRecord]>

    public init(defaults: UserDefaults = .standard, key: String = "ferv.sessions") {
        self.storage = UserDefaultsJSONStore(defaults: defaults, key: key)
    }

    public func load() -> [SessionRecord] {
        storage.load(fallback: [])
    }

    public func save(_ records: [SessionRecord]) {
        storage.save(records)
    }
}
