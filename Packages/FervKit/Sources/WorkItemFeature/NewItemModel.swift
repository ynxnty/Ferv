import Domain
import Foundation
import Observation

/// An issue or pull request that is being written.
@MainActor
@Observable
public final class NewItemModel: Identifiable {
    public var title = ""
    public var body = ""
    /// The branch with the changes. Only for pull requests.
    public var source = ""
    /// The branch to merge into. Only for pull requests.
    public var target = ""

    public let kind: WorkItemKind
    public let repository: Repository
    public private(set) var branches: RepositoryBranches?
    public private(set) var isSubmitting = false
    public private(set) var failure: String?

    private let language: Language
    private let github: any GitHubEditing & GitHubPullRequests

    init(kind: WorkItemKind, repository: Repository, language: Language, github: any GitHubEditing & GitHubPullRequests) {
        self.kind = kind
        self.repository = repository
        self.language = language
        self.github = github
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    public var isEmpty: Bool { (title + body).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var canSubmit: Bool {
        guard !isSubmitting, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return kind == .issue || (!source.isEmpty && !target.isEmpty && source != target)
    }

    public func loadBranches() async {
        guard kind == .pullRequest else { return }
        failure = nil
        do {
            let branches = try await github.branches(in: repository.fullName)
            self.branches = branches
            if target.isEmpty { target = branches.defaultBranch }
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
        }
    }

    /// Creates the item on GitHub. Everything that was written stays if that fails.
    public func submit() async -> WorkItemID? {
        guard canSubmit else { return nil }
        isSubmitting = true
        failure = nil
        defer { isSubmitting = false }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let number = switch kind {
            case .issue:
                try await github.createIssue(title: title, body: body, in: repository.fullName)
            case .pullRequest:
                try await github.createPullRequest(
                    NewPullRequest(title: title, body: body, source: source, target: target), in: repository.fullName
                )
            }
            return WorkItemID(repository: repository.fullName, number: number)
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
            return nil
        }
    }
}
