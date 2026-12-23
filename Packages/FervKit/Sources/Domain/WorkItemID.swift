/// Identifies an issue or pull request. GitHub numbers are only unique within one repository.
public struct WorkItemID: Hashable, Codable, Sendable {
    /// The repository's `owner/name`.
    public let repository: String
    public let number: Int

    public init(repository: String, number: Int) {
        self.repository = repository
        self.number = number
    }

    public func belongs(to other: Repository) -> Bool { repository.lowercased() == other.id }
}
