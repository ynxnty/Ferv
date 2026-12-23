import Domain
import Foundation

extension GitHubClient: GitHubPullRequests {
    private struct RepositoryDTO: Decodable { let defaultBranch: String }
    private struct BranchDTO: Decodable { let name: String }
    private struct NumberDTO: Decodable { let number: Int }

    public func branches(in repository: String) async throws -> RepositoryBranches {
        async let info = fetchJSON(RepositoryDTO.self, path: "repos/\(repository)")
        async let branches: [BranchDTO] = paginated("repos/\(repository)/branches")
        return try await RepositoryBranches(defaultBranch: info.defaultBranch, names: branches.map(\.name))
    }

    public func openPullRequest(from branch: String, in repository: String) async throws -> Int? {
        let owner = repository.split(separator: "/").first.map(String.init) ?? ""
        // The branch name goes into a query, where characters such as `#` and `&` have a meaning.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))
        let head = "\(owner):\(branch)".addingPercentEncoding(withAllowedCharacters: allowed) ?? branch
        let pulls = try await fetchJSON([NumberDTO].self, path: "repos/\(repository)/pulls?state=open&head=\(head)")
        return pulls.first?.number
    }

    public func createPullRequest(_ pullRequest: NewPullRequest, in repository: String) async throws -> Int {
        let data = try await api([
            "repos/\(repository)/pulls", "--method", "POST",
            "--raw-field", "title=\(pullRequest.title)", "--raw-field", "body=\(pullRequest.body)",
            "--raw-field", "head=\(pullRequest.source)", "--raw-field", "base=\(pullRequest.target)",
        ])
        return try decode(NumberDTO.self, from: data).number
    }
}
