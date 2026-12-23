import Domain
import Foundation
import Observation

/// The confirmation before an item is merged or closed.
@MainActor
@Observable
public final class ClosingModel: Identifiable {
    public enum Action: Equatable, Sendable {
        case merge
        /// Closes an issue, or a pull request without merging it.
        case close
    }

    /// Refreshed when the confirmation opens, so that it shows the current checks.
    public private(set) var item: WorkItemDetail
    /// Whether the pull request has commits that were not on screen before.
    public private(set) var hasNewCommits = false
    public let action: Action
    public let localWork: LocalWork
    /// Whether to remove the worktree as well. Work that would be lost is confirmed separately (WT-4).
    public var removesWorktree = false
    public var method: MergeMethod?
    public private(set) var options: MergeOptions?
    public private(set) var isSubmitting = false
    public private(set) var failure: String?

    private let language: Language
    private let github: any GitHub & GitHubClosing
    private let mergeMethods: any MergeMethodStore

    init(
        item: WorkItemDetail, action: Action, localWork: LocalWork, language: Language,
        github: any GitHub & GitHubClosing, mergeMethods: any MergeMethodStore
    ) {
        self.item = item
        self.action = action
        self.localWork = localWork
        self.language = language
        self.github = github
        self.mergeMethods = mergeMethods
    }

    public func translate(_ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        I18n.translate(language, text, vars)
    }

    /// A Session of another item only ends if its work is merged or its worktree goes away.
    public var endsSession: Bool {
        guard let owner = localWork.sessionItem else { return false }
        return owner == item.id || action == .merge || removesWorktree
    }

    public var canSubmit: Bool {
        guard !isSubmitting else { return false }
        return action == .close || (options?.blocker == nil && method != nil)
    }

    public func load() async {
        guard action == .merge else { return }
        failure = nil
        do {
            async let fresh = github.fetchWorkItemDetail(item.id)
            let options = try await github.mergeOptions(for: item.id)
            let current = try await fresh
            hasNewCommits = current.headSHA != item.headSHA
            item = current
            self.options = options
            let last = mergeMethods.method(for: item.id.repository)
            method = last.flatMap { options.methods.contains($0) ? $0 : nil } ?? options.methods.first
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
        }
    }

    /// Changes the item on GitHub. Returns whether that succeeded; only then may local work be touched.
    public func submit() async -> Bool {
        guard canSubmit else { return false }
        isSubmitting = true
        failure = nil
        defer { isSubmitting = false }
        do {
            switch action {
            case .merge:
                guard let method else { return false }
                try await github.merge(item.id, method: method, commit: item.headSHA)
                mergeMethods.save(method, for: item.id.repository)
            case .close:
                try await github.setOpen(false, item.id)
            }
            return true
        } catch {
            failure = ErrorMessage.text(for: error, language: language)
            return false
        }
    }
}
