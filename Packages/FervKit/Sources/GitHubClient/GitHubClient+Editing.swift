import Domain
import Foundation

extension GitHubClient: GitHubEditing {
    private struct BodyDTO: Decodable { let body: String? }

    // Pull requests share their number, description, and comments with the issues endpoint.

    public func addComment(_ body: String, to id: WorkItemID) async throws {
        _ = try await api([
            "repos/\(id.repository)/issues/\(id.number)/comments", "--method", "POST", "--raw-field", "body=\(body)",
        ])
    }

    public func setTask(_ task: MarkdownTask, done: Bool, in id: WorkItemID) async throws {
        let path = "repos/\(id.repository)/issues/\(id.number)"
        let latest = try await fetchJSON(BodyDTO.self, path: path).body ?? ""
        guard let changed = task.setting(done: done, in: latest) else { throw GitHubAPIError.taskNotFound }
        guard changed != latest else { return }
        _ = try await api([path, "--method", "PATCH", "--raw-field", "body=\(changed)"])
    }
}
