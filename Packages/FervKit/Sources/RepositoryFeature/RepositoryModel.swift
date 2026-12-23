import Domain
import Foundation
import Observation

/// Why a repository could not be registered.
public enum RepositoryRegistrationError: Equatable, Sendable {
    case invalidRepository
    case invalidLocalPath
    case notGitRepository
    case remoteMismatch(expected: String, found: [String])
    case githubRepositoryNotFound(String)
    case githubUnavailable
}

/// Holds the registered repositories, the current selection, and registration validation.
@MainActor
@Observable
public final class RepositoryModel {
    public var language: Language
    public private(set) var repositories: [Repository]
    public private(set) var selectedRepositoryID: String?
    public private(set) var registrationError: RepositoryRegistrationError?
    public var openCounts: [String: Int] = [:]

    private let store: any RepositoryStore
    private let git: any Git
    private let github: any GitHub

    public init(
        store: any RepositoryStore,
        git: any Git,
        github: any GitHub,
        language: Language = .en
    ) {
        self.store = store
        self.git = git
        self.github = github
        self.language = language
        let registry = store.load()
        self.repositories = registry.repositories
        if let selected = registry.selectedRepositoryID,
           registry.repositories.contains(where: { $0.id == selected }) {
            self.selectedRepositoryID = selected
        } else {
            self.selectedRepositoryID = registry.repositories.first?.id
        }
    }

    public var selectedRepository: Repository? {
        repositories.first { $0.id == selectedRepositoryID }
    }

    public func select(_ repository: Repository) {
        guard repositories.contains(where: { $0.id == repository.id }) else { return }
        selectedRepositoryID = repository.id
        persist()
    }

    public func isSelected(_ repository: Repository) -> Bool {
        selectedRepositoryID == repository.id
    }

    public func repository(named fullName: String) -> Repository? {
        repositories.first { $0.id == fullName.lowercased() }
    }

    public func openCount(for repository: Repository) -> Int {
        openCounts[repository.id] ?? 0
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    public func clearRegistrationError() {
        registrationError = nil
    }

    public func register(input: String, localPath: String) async -> Bool {
        registrationError = nil
        guard let slug = RepositorySlug(parsing: input) else {
            registrationError = .invalidRepository
            return false
        }
        guard !localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            registrationError = .invalidLocalPath
            return false
        }

        let root: String
        switch await git.checkRepository(at: localPath, expected: slug) {
        case .notGitRepository:
            registrationError = .notGitRepository
            return false
        case .remoteMismatch(let remotes):
            registrationError = .remoteMismatch(expected: slug.fullName, found: remotes)
            return false
        case .valid(let validRoot):
            root = validRoot
        }

        let canonicalName: String
        switch await github.lookupRepository(slug.fullName) {
        case .found(let fullName):
            canonicalName = fullName
        case .notFound:
            registrationError = .githubRepositoryNotFound(slug.fullName)
            return false
        case .unavailable:
            registrationError = .githubUnavailable
            return false
        }

        let repository = Repository(fullName: canonicalName, localPath: root)
        if let index = repositories.firstIndex(where: { $0.id == repository.id }) {
            repositories[index] = repository
        } else {
            repositories.append(repository)
        }
        selectedRepositoryID = repository.id
        persist()
        if let count = await github.openItemCount(repository.fullName) {
            openCounts[repository.id] = count
        }
        return true
    }

    public func refreshOpenCounts() async {
        for repository in repositories {
            if let count = await github.openItemCount(repository.fullName) {
                openCounts[repository.id] = count
            }
        }
    }

    public var registrationErrorMessage: String? {
        guard let registrationError else { return nil }
        switch registrationError {
        case .invalidRepository:
            return translate("Enter a GitHub repository URL or owner/name.")
        case .invalidLocalPath:
            return translate("Enter a local path.")
        case .notGitRepository:
            return translate("The local path is not a Git repository.")
        case .remoteMismatch(let expected, let found):
            if found.isEmpty {
                return translate("No remote matches {{expected}}.", ["expected": expected])
            }
            return translate(
                "The remote does not match {{expected}}. Found: {{found}}",
                ["expected": expected, "found": found.joined(separator: ", ")]
            )
        case .githubRepositoryNotFound(let name):
            return translate("GitHub repository {{name}} was not found.", ["name": name])
        case .githubUnavailable:
            return translate("Could not check GitHub. Check your GitHub connection in Settings.")
        }
    }

    private func persist() {
        store.save(RepositoryRegistry(repositories: repositories, selectedRepositoryID: selectedRepositoryID))
    }
}
