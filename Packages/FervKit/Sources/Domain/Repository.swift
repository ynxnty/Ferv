import Foundation

/// A GitHub repository identified by its owner and name.
public struct RepositorySlug: Hashable, Codable, Sendable {
    public let owner: String
    public let name: String

    public init(owner: String, name: String) {
        self.owner = owner
        self.name = name
    }

    /// Parses `owner/name`, a GitHub web URL, or an SSH remote URL.
    public init?(parsing input: String) {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let prefixes = [
            "git@github.com:",
            "ssh://git@github.com/",
            "https://github.com/",
            "https://www.github.com/",
            "http://github.com/",
            "http://www.github.com/",
            "github.com/",
        ]
        if let prefix = prefixes.first(where: { value.lowercased().hasPrefix($0) }) {
            value = String(value.dropFirst(prefix.count))
        } else if value.contains("://") || value.lowercased().hasPrefix("git@") {
            return nil
        }

        while value.hasSuffix("/") { value.removeLast() }
        if value.lowercased().hasSuffix(".git") { value.removeLast(4) }

        let parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return nil }
        let owner = parts[0]
        let name = parts[1]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard !owner.isEmpty, !name.isEmpty, owner != ".", owner != "..", name != ".", name != "..",
              owner.unicodeScalars.allSatisfy(allowed.contains),
              name.unicodeScalars.allSatisfy(allowed.contains)
        else { return nil }

        self.owner = owner
        self.name = name
    }

    public var fullName: String { "\(owner)/\(name)" }

    public func matches(_ other: RepositorySlug) -> Bool {
        fullName.caseInsensitiveCompare(other.fullName) == .orderedSame
    }
}

/// A registered GitHub repository and its local clone.
public struct Repository: Codable, Equatable, Sendable, Identifiable {
    public let fullName: String
    public let localPath: String

    public init(fullName: String, localPath: String) {
        self.fullName = fullName
        self.localPath = localPath
    }

    public var id: String { fullName.lowercased() }

    public var name: String {
        fullName.split(separator: "/").last.map(String.init) ?? fullName
    }
}

/// The registered repositories and which one is selected.
public struct RepositoryRegistry: Codable, Equatable, Sendable {
    public var repositories: [Repository]
    public var selectedRepositoryID: String?

    public init(repositories: [Repository] = [], selectedRepositoryID: String? = nil) {
        self.repositories = repositories
        self.selectedRepositoryID = selectedRepositoryID
    }
}

/// Stores and restores the registered repositories.
public protocol RepositoryStore {
    func load() -> RepositoryRegistry
    func save(_ registry: RepositoryRegistry)
}
