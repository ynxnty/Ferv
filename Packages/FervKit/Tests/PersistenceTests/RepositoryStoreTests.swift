import Domain
import Foundation
import Persistence
import Testing

private func makeDefaults() -> (UserDefaults, String) {
    let suite = "ferv.repo-tests.\(UUID().uuidString)"
    return (UserDefaults(suiteName: suite)!, suite)
}

@Test func repositoriesAndSelectionSurviveARoundTrip() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let repositories = [
        Repository(fullName: "acme/web", localPath: "/Users/dev/web"),
        Repository(fullName: "acme/api", localPath: "/Users/dev/api"),
    ]
    let store = UserDefaultsRepositoryStore(defaults: defaults)

    store.save(RepositoryRegistry(repositories: repositories, selectedRepositoryID: "acme/api"))

    let restored = UserDefaultsRepositoryStore(defaults: defaults).load()
    #expect(restored.repositories == repositories)
    #expect(restored.selectedRepositoryID == "acme/api")
}

@Test func missingRepositoriesUseAnEmptyRegistry() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(UserDefaultsRepositoryStore(defaults: defaults).load() == RepositoryRegistry())
}

@Test func corruptRepositoriesUseAnEmptyRegistry() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    defaults.set(Data("not json".utf8), forKey: "ferv.repositories")
    #expect(UserDefaultsRepositoryStore(defaults: defaults).load() == RepositoryRegistry())
}
