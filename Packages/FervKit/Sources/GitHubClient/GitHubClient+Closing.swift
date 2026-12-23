import Domain
import Foundation

extension GitHubClient: GitHubClosing {
    private struct MergeStateDTO: Decodable {
        struct Payload: Decodable { let repository: Repository }
        struct Repository: Decodable {
            let mergeCommitAllowed: Bool
            let squashMergeAllowed: Bool
            let rebaseMergeAllowed: Bool
            let pullRequest: PullRequest
        }
        struct PullRequest: Decodable {
            let mergeStateStatus: String
            let reviewDecision: String?
        }
        let data: Payload
    }

    public func mergeOptions(for id: WorkItemID) async throws -> MergeOptions {
        let query = """
        query($owner: String!, $name: String!, $number: Int!) {
          repository(owner: $owner, name: $name) {
            mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed
            pullRequest(number: $number) { mergeStateStatus reviewDecision }
          }
        }
        """
        var state = try await graphQL(MergeStateDTO.self, query: query, id: id).data.repository
        // GitHub works the state out in the background after it was first asked for.
        for _ in 0..<5 where state.pullRequest.mergeStateStatus == "UNKNOWN" {
            try await Task.sleep(for: mergeStateDelay)
            state = try await graphQL(MergeStateDTO.self, query: query, id: id).data.repository
        }
        let allowed: [(MergeMethod, Bool)] = [
            (.merge, state.mergeCommitAllowed), (.squash, state.squashMergeAllowed), (.rebase, state.rebaseMergeAllowed),
        ]
        return MergeOptions(methods: allowed.filter(\.1).map(\.0), blocker: Self.blocker(state.pullRequest))
    }

    private static func blocker(_ pull: MergeStateDTO.PullRequest) -> MergeBlocker? {
        switch pull.mergeStateStatus {
        case "DIRTY": return .conflicts
        case "DRAFT": return .draft
        case "BEHIND": return .behind
        case "BLOCKED":
            switch pull.reviewDecision {
            case "REVIEW_REQUIRED": return .reviewRequired
            case "CHANGES_REQUESTED": return .changesRequested
            default: return .rules
            }
        default: return nil // CLEAN, UNSTABLE, HAS_HOOKS, and UNKNOWN: GitHub has the last word.
        }
    }

    public func merge(_ id: WorkItemID, method: MergeMethod, commit: String?) async throws {
        var arguments = [
            "repos/\(id.repository)/pulls/\(id.number)/merge", "--method", "PUT", "--raw-field", "merge_method=\(method.rawValue)",
        ]
        if let commit { arguments += ["--raw-field", "sha=\(commit)"] }
        _ = try await api(arguments)
    }

    public func setOpen(_ isOpen: Bool, _ id: WorkItemID) async throws {
        _ = try await api([
            "repos/\(id.repository)/issues/\(id.number)", "--method", "PATCH", "--raw-field", "state=\(isOpen ? "open" : "closed")",
        ])
    }

    private struct StateDTO: Decodable {
        struct PullRequest: Decodable { let mergedAt: Date? }
        let state: String
        let pullRequest: PullRequest?
    }

    public func state(of id: WorkItemID) async throws -> WorkItemState {
        let item = try await fetchJSON(StateDTO.self, path: "repos/\(id.repository)/issues/\(id.number)")
        if item.pullRequest?.mergedAt != nil { return .merged }
        return item.state == "open" ? .open : .closed
    }
}
