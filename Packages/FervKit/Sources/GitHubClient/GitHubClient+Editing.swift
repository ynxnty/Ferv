import Domain
import Foundation

extension GitHubClient: GitHubEditing {
    private struct BodyDTO: Decodable { let body: String? }

    // Pull requests share their number, description, and comments with the issues endpoint.

    public func createIssue(title: String, body: String, in repository: String) async throws -> Int {
        struct NumberDTO: Decodable { let number: Int }
        let data = try await api([
            "repos/\(repository)/issues", "--method", "POST", "--raw-field", "title=\(title)", "--raw-field", "body=\(body)",
        ])
        return try decode(NumberDTO.self, from: data).number
    }

    public func addComment(_ body: String, to id: WorkItemID) async throws {
        _ = try await api([
            "repos/\(id.repository)/issues/\(id.number)/comments", "--method", "POST", "--raw-field", "body=\(body)",
        ])
    }

    public func submitReview(_ review: WorkItemReview, commit: String?, on id: WorkItemID) async throws {
        let (event, comment): (String, String)
        switch review {
        case .approve(let text): (event, comment) = ("APPROVE", text)
        case .requestChanges(let text): (event, comment) = ("REQUEST_CHANGES", text)
        }
        var arguments = ["repos/\(id.repository)/pulls/\(id.number)/reviews", "--method", "POST", "--raw-field", "event=\(event)"]
        if !comment.isEmpty { arguments += ["--raw-field", "body=\(comment)"] }
        if let commit { arguments += ["--raw-field", "commit_id=\(commit)"] }
        _ = try await api(arguments)
    }

    public func setTask(_ task: MarkdownTask, done: Bool, in id: WorkItemID) async throws {
        let path = "repos/\(id.repository)/issues/\(id.number)"
        let latest = try await fetchJSON(BodyDTO.self, path: path).body ?? ""
        guard let changed = task.setting(done: done, in: latest) else { throw GitHubAPIError.taskNotFound }
        guard changed != latest else { return }
        _ = try await api([path, "--method", "PATCH", "--raw-field", "body=\(changed)"])
    }
}
