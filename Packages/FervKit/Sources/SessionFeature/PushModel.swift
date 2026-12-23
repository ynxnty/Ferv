import Domain
import Foundation
import Observation

/// Shows what a Session on a pull request would push. Nothing is pushed before `submit()`.
@MainActor
@Observable
public final class PushModel: Identifiable {
    public private(set) var unpushed: UnpushedChanges?
    public private(set) var isLoading = false
    public private(set) var isSubmitting = false
    public private(set) var failure: String?

    public let record: SessionRecord
    /// The branch of the pull request.
    public let branch: String
    public let repository: Repository
    private let language: Language
    private let git: any GitPublishing

    public init(record: SessionRecord, branch: String, repository: Repository, language: Language, git: any GitPublishing) {
        self.record = record
        self.branch = branch
        self.repository = repository
        self.language = language
        self.git = git
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    /// Whether commits on GitHub will be replaced, which happens after a rebase.
    public var replacesHistory: Bool { unpushed?.replacedCommits.isEmpty == false }

    public var canSubmit: Bool { !isLoading && !isSubmitting && unpushed?.changes.commits.isEmpty == false }

    public func load() async {
        isLoading = true
        failure = nil
        do {
            unpushed = nil
            let loaded = try await git.unpushedChanges(inWorktree: record.worktree.path, in: repository)
            // The agent can check out another branch. Its commits do not belong to this pull request.
            if loaded.changes.branch == branch {
                unpushed = loaded
            } else {
                failure = translate(
                    "The worktree is on {{current}}, but this pull request uses {{branch}}. Check out that branch first.",
                    ["current": loaded.changes.branch, "branch": branch]
                )
            }
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
        }
        isLoading = false
    }

    /// Returns whether the commits were pushed.
    public func submit() async -> Bool {
        guard canSubmit, let unpushed else { return false }
        isSubmitting = true
        failure = nil
        defer { isSubmitting = false }
        do {
            try await git.push(
                worktree: record.worktree.path, commit: unpushed.changes.head, to: branch, replacingHistory: replacesHistory,
                in: repository
            )
            return true
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
            return false
        }
    }
}
