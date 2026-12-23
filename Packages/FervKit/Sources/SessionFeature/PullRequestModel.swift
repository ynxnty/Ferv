import Domain
import Foundation
import Observation

/// Prepares the pull request for a Session's commits. Nothing is pushed before `submit()`.
@MainActor
@Observable
public final class PullRequestModel: Identifiable {
    public var title: String
    public var body: String
    /// The branch to merge into.
    public private(set) var target = ""
    public private(set) var branches: RepositoryBranches?
    public private(set) var changes: BranchChanges?
    /// An open pull request that already exists for the branch. Submitting only adds commits to it.
    public private(set) var existing: Int?
    public private(set) var isLoading = false
    public private(set) var isSubmitting = false
    public private(set) var failure: String?

    public let record: SessionRecord
    public let repository: Repository
    private let language: Language
    private let git: any GitPublishing
    private let github: any GitHubPullRequests

    public init(
        record: SessionRecord, issueTitle: String, repository: Repository, language: Language,
        git: any GitPublishing, github: any GitHubPullRequests
    ) {
        self.record = record
        self.repository = repository
        self.language = language
        self.git = git
        self.github = github
        title = issueTitle
        // GitHub links the pull request to the issue through this keyword.
        body = "Closes #\(record.itemID.number)"
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    /// Whether the worktree is on a branch that others work on, which must not be pushed to directly.
    public var isOnSharedBranch: Bool {
        changes.map { $0.branch == target || $0.branch == branches?.defaultBranch } ?? false
    }

    public var canSubmit: Bool {
        !isLoading && !isOnSharedBranch && !isSubmitting && changes?.commits.isEmpty == false
            && (existing != nil || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// GitHub only closes issues from pull requests into the default branch.
    public var linksTheIssue: Bool { branches.map { target == $0.defaultBranch } ?? true }

    public func load() async {
        await perform(\.isLoading) {
            let branches = try await self.github.branches(in: self.repository.fullName)
            self.branches = branches
            if self.target.isEmpty { self.target = branches.defaultBranch }
            try await self.loadChanges()
        }
    }

    public func setTarget(_ branch: String) async {
        guard branch != target else { return }
        target = branch
        changes = nil
        await perform(\.isLoading) { try await self.loadChanges() }
    }

    /// Pushes the branch and creates the pull request. Safe to repeat after any failure.
    public func submit() async -> WorkItemID? {
        guard canSubmit, let changes else { return nil }
        var number: Int?
        await perform(\.isSubmitting) {
            try await self.git.push(
                worktree: self.record.worktree.path, commit: changes.head, to: changes.branch, replacingHistory: false,
                in: self.repository
            )
            // An earlier attempt may have created it although the answer was lost.
            self.existing = try await self.github.openPullRequest(from: changes.branch, in: self.repository.fullName)
            if let existing = self.existing {
                number = existing
            } else {
                number = try await self.github.createPullRequest(
                    NewPullRequest(title: self.title, body: self.body, source: changes.branch, target: self.target),
                    in: self.repository.fullName
                )
            }
        }
        return number.map { WorkItemID(repository: repository.fullName, number: $0) }
    }

    private func loadChanges() async throws {
        let target = target
        let loaded = try await git.changes(inWorktree: record.worktree.path, against: target, in: repository)
        let existing = try await github.openPullRequest(from: loaded.branch, in: repository.fullName)
        // Another branch may have been chosen in the meantime.
        guard target == self.target else { return }
        changes = loaded
        self.existing = existing
    }

    private func perform(
        _ activity: ReferenceWritableKeyPath<PullRequestModel, Bool>, _ work: @MainActor () async throws -> Void
    ) async {
        self[keyPath: activity] = true
        failure = nil
        do {
            try await work()
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
        }
        self[keyPath: activity] = false
    }
}
