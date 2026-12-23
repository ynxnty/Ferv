import Domain
import Foundation

/// Implements Domain's GitHub protocol through the `gh` CLI.
public struct GitHubClient: GitHub {
    private let environment: [String: String]
    private let homeDirectory: URL
    private let homebrewDirectories: [URL]
    private let tokenProvider: any GitHubTokenProvider
    let mergeStateDelay: Duration

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        tokenProvider: any GitHubTokenProvider = GhTokenProvider(),
        mergeStateDelay: Duration = .seconds(1)
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.homebrewDirectories = homebrewDirectories
        self.tokenProvider = tokenProvider
        self.mergeStateDelay = mergeStateDelay
    }

    public func locateExecutable() async -> String? {
        ExecutableLocator.locate(
            "gh",
            environment: environment,
            homeDirectory: homeDirectory,
            extraDirectories: homebrewDirectories
        )
    }

    public func connection() async -> GitHubConnectionState {
        guard let path = await locateExecutable() else { return .notInstalled }
        // Reading the saved username works even when GitHub is unreachable.
        if let username = await configuredUsername(path) {
            return .connected(username: username)
        }
        let output = await ProcessRunner.run(path, ["api", "user", "--jq", ".login"])
        if output.exitCode == 0 {
            let username = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !username.isEmpty { return .connected(username: username) }
            return .unavailable
        }
        let error = output.standardError.lowercased()
        if output.exitCode == 4 || error.contains("not logged") || error.contains("auth login") {
            return .notLoggedIn
        }
        return .unavailable
    }

    private func configuredUsername(_ path: String) async -> String? {
        let output = await ProcessRunner.run(path, ["config", "get", "-h", "github.com", "user"])
        guard output.exitCode == 0 else { return nil }
        let username = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return username.isEmpty ? nil : username
    }

    public func token() async -> GitHubToken? {
        guard let path = await locateExecutable() else { return nil }
        return await tokenProvider.token(executablePath: path)
    }

    public func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup {
        guard let path = await locateExecutable() else { return .unavailable }
        let output = await ProcessRunner.run(path, ["api", "repos/\(fullName)", "--jq", ".full_name"])
        if output.exitCode == 0 {
            let canonical = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            return canonical.isEmpty ? .unavailable : .found(fullName: canonical)
        }
        let error = output.standardError.lowercased()
        if error.contains("not found") || error.contains("http 404") {
            return .notFound
        }
        return .unavailable
    }

    public func openItemCount(_ fullName: String) async -> Int? {
        guard let path = await locateExecutable() else { return nil }
        let output = await ProcessRunner.run(path, ["api", "repos/\(fullName)", "--jq", ".open_issues_count"])
        guard output.exitCode == 0 else { return nil }
        return Int(output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Work items

    public func fetchWorkItems(in repository: String) async throws -> [WorkItemSummary] {
        let issues: [IssueListItem] = try await paginated("repos/\(repository)/issues?state=all")
        let pulls: [PullListItem] = try await paginated("repos/\(repository)/pulls?state=all")
        let reviewers = pulls.contains { $0.state == "open" } ? try await openPullRequestReviewers(in: repository) : [:]
        let pullInfo = Dictionary(pulls.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })

        var result: [WorkItemSummary] = []
        var seenPullNumbers: Set<Int> = []

        for issue in issues {
            let labels = issue.labels.map { WorkItemLabel(name: $0.name, color: $0.color) }
            let id = WorkItemID(repository: repository, number: issue.number)
            if issue.pullRequest != nil {
                seenPullNumbers.insert(issue.number)
                let pull = pullInfo[issue.number]
                let state: WorkItemState
                if pull?.mergedAt != nil {
                    state = .merged
                } else {
                    state = issue.state == "open" ? .open : .closed
                }
                result.append(WorkItemSummary(
                    id: id,
                    kind: .pullRequest,
                    title: issue.title,
                    state: state,
                    author: issue.user?.login ?? "unknown",
                    labels: labels,
                    updatedAt: issue.updatedAt,
                    commentCount: issue.comments ?? 0,
                    sourceBranch: pull?.head.ref,
                    targetBranch: pull?.base.ref,
                    reviewers: reviewers[issue.number] ?? []
                ))
            } else {
                result.append(WorkItemSummary(
                    id: id,
                    kind: .issue,
                    title: issue.title,
                    state: issue.state == "open" ? .open : .closed,
                    author: issue.user?.login ?? "unknown",
                    labels: labels,
                    updatedAt: issue.updatedAt,
                    commentCount: issue.comments ?? 0
                ))
            }
        }

        // Guard against a pull request missing from the issues endpoint.
        for pull in pulls where !seenPullNumbers.contains(pull.number) {
            let state: WorkItemState = pull.mergedAt != nil ? .merged : (pull.state == "open" ? .open : .closed)
            result.append(WorkItemSummary(
                id: WorkItemID(repository: repository, number: pull.number),
                kind: .pullRequest,
                title: pull.title,
                state: state,
                author: pull.user?.login ?? "unknown",
                labels: pull.labels.map { WorkItemLabel(name: $0.name, color: $0.color) },
                updatedAt: pull.updatedAt,
                commentCount: 0,
                sourceBranch: pull.head.ref,
                targetBranch: pull.base.ref,
                reviewers: reviewers[pull.number] ?? []
            ))
        }
        // An item that moves between pages while they are fetched can appear twice.
        var seen: Set<WorkItemID> = []
        return result.filter { seen.insert($0.id).inserted }
    }

    public func fetchWorkItemDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        let issue = try await fetchJSON(IssueDetailDTO.self, path: "repos/\(id.repository)/issues/\(id.number)")
        if issue.pullRequest != nil {
            return try await fetchPullRequestDetail(id)
        }

        async let commentsTask: [CommentDTO] = paginated("repos/\(id.repository)/issues/\(id.number)/comments")
        async let linkedTask = linkedItems(id)
        let (comments, linked) = try await (commentsTask, linkedTask)
        return WorkItemDetail(
            id: id,
            kind: .issue,
            title: issue.title,
            state: issue.state == "open" ? .open : .closed,
            author: issue.user?.login ?? "unknown",
            body: issue.body ?? "",
            createdAt: issue.createdAt,
            updatedAt: issue.updatedAt,
            labels: issue.labels.map { WorkItemLabel(name: $0.name, color: $0.color) },
            assignees: (issue.assignees ?? []).compactMap { $0.login.map(WorkItemPerson.init(login:)) },
            milestone: issue.milestone?.title,
            linkedItems: linked,
            comments: comments.map(\.comment),
            url: issue.htmlUrl ?? ""
        )
    }

    private func fetchPullRequestDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        let pull = try await fetchJSON(PullDetailDTO.self, path: "repos/\(id.repository)/pulls/\(id.number)")
        async let commentsTask: [CommentDTO] = paginated("repos/\(id.repository)/issues/\(id.number)/comments")
        async let linkedTask = linkedItems(id)
        async let reviewCommentsTask: [ReviewCommentDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/comments")
        async let reviewsTask: [ReviewDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/reviews")
        async let commitsTask: [CommitDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/commits")
        async let filesTask: [FileDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/files")

        var checks: [WorkItemCheck] = []
        if let headSHA = pull.head.sha, !headSHA.isEmpty {
            checks = try await fetchChecks(repository: id.repository, sha: headSHA)
        }
        let linked = try await linkedTask
        let reviews = try await reviewsTask
        let commits = try await commitsTask
        let files = try await filesTask
        // GitHub shows review texts and code comments in the same conversation as ordinary comments.
        let comments = try await (
            commentsTask.map(\.comment) + reviews.compactMap(\.comment) + reviewCommentsTask.map(\.comment)
        ).sorted { $0.createdAt < $1.createdAt }

        let state: WorkItemState
        if pull.mergedAt != nil || pull.merged == true {
            state = .merged
        } else {
            state = pull.state == "open" ? .open : .closed
        }

        return WorkItemDetail(
            id: id,
            kind: .pullRequest,
            title: pull.title,
            state: state,
            author: pull.user?.login ?? "unknown",
            body: pull.body ?? "",
            createdAt: pull.createdAt,
            updatedAt: pull.updatedAt,
            labels: pull.labels.map { WorkItemLabel(name: $0.name, color: $0.color) },
            assignees: (pull.assignees ?? []).compactMap { $0.login.map(WorkItemPerson.init(login:)) },
            milestone: pull.milestone?.title,
            linkedItems: linked,
            comments: comments,
            sourceBranch: pull.head.ref,
            targetBranch: pull.base.ref,
            isFromFork: pull.head.repo?.fullName != pull.base.repo?.fullName,
            headSHA: pull.head.sha,
            url: pull.htmlUrl ?? "",
            checks: checks,
            reviewers: reviewers(
                from: (pull.requestedReviewers ?? []) + (pull.requestedTeams ?? []).map { LoginUser(login: $0.slug) },
                reviews: reviews,
                author: pull.user?.login
            ),
            commits: commits.map { commit in
                WorkItemCommit(
                    sha: commit.sha,
                    message: commit.commit.message,
                    author: commit.author?.login ?? commit.commit.author?.name ?? "unknown",
                    date: commit.commit.author?.date ?? commit.commit.committer?.date ?? pull.updatedAt
                )
            },
            files: files.map { file in
                WorkItemFileDiff(
                    path: file.filename,
                    additions: file.additions,
                    deletions: file.deletions,
                    patch: file.patch
                )
            }
        )
    }

    private func fetchChecks(repository: String, sha: String) async throws -> [WorkItemCheck] {
        async let runsTask = fetchJSON(CheckRunsDTO.self, path: "repos/\(repository)/commits/\(sha)/check-runs?per_page=100")
        async let statusTask = fetchJSON(CombinedStatusDTO.self, path: "repos/\(repository)/commits/\(sha)/status?per_page=100")
        let (runs, combined) = try await (runsTask, statusTask)
        return runs.checkRuns.map { run in
            WorkItemCheck(name: run.name, status: Self.status(of: run), url: run.htmlUrl)
        } + combined.statuses.map { status in
            WorkItemCheck(name: status.context, status: Self.status(of: status.state), url: status.targetUrl)
        }
    }

    private static func status(of run: CheckRunDTO) -> WorkItemCIStatus {
        guard run.status == "completed" else { return .running }
        return ["success", "neutral", "skipped"].contains(run.conclusion ?? "") ? .passed : .failed
    }

    private static func status(of state: String) -> WorkItemCIStatus {
        switch state {
        case "success": return .passed
        case "pending": return .running
        default: return .failed
        }
    }

    private func reviewers(from requested: [LoginUser], reviews: [ReviewDTO], author: String?) -> [WorkItemReviewer] {
        var order: [String] = []
        var verdicts: [String: WorkItemReviewVerdict] = [:]

        for user in requested {
            guard let login = user.login, verdicts[login] == nil else { continue }
            order.append(login)
            verdicts[login] = .pending
        }

        let sortedReviews = reviews
            .filter { $0.submittedAt != nil }
            .sorted { ($0.submittedAt ?? .distantPast) < ($1.submittedAt ?? .distantPast) }
        for review in sortedReviews {
            // A requested reviewer is pending again, whatever they answered before.
            guard let login = review.user?.login, login != author,
                  !requested.contains(where: { $0.login == login })
            else { continue }
            if verdicts[login] == nil { order.append(login) }
            switch review.state.uppercased() {
            case "APPROVED":
                verdicts[login] = .approved
            case "CHANGES_REQUESTED":
                verdicts[login] = .changesRequested
            case "DISMISSED":
                verdicts[login] = .commented
            default:
                // A comment does not withdraw an earlier verdict.
                verdicts[login] = verdicts[login] ?? .commented
            }
        }
        return order.compactMap { login in
            verdicts[login].map { WorkItemReviewer(login: login, verdict: $0) }
        }
    }

    /// The reviewers of every open pull request. The list endpoint does not contain verdicts, and GitHub's own
    /// `reviewDecision` is empty unless a branch rule requires reviews.
    private func openPullRequestReviewers(in repository: String) async throws -> [Int: [WorkItemReviewer]] {
        let query = """
        query($owner: String!, $name: String!, $after: String) {
          repository(owner: $owner, name: $name) {
            pullRequests(states: OPEN, first: 50, after: $after) {
              pageInfo { hasNextPage endCursor }
              nodes {
                number
                reviewRequests(first: 20) { nodes { requestedReviewer { ... on User { login } ... on Bot { login } ... on Team { slug } } } }
                latestOpinionatedReviews(first: 20) { nodes { state author { login } } }
              }
            }
          }
        }
        """
        var result: [Int: [WorkItemReviewer]] = [:]
        var cursor: String?
        repeat {
            let page = try await graphQL(ReviewStatesDTO.self, query: query, repository: repository, variables: cursor.map { ["after": $0] } ?? [:])
                .data.repository.pullRequests
            for pull in page.nodes {
                let requested = pull.reviewRequests.nodes.compactMap { $0.requestedReviewer?.login ?? $0.requestedReviewer?.slug }
                let given = pull.latestOpinionatedReviews.nodes.compactMap { review -> WorkItemReviewer? in
                    // Whoever is asked again is pending again.
                    guard let login = review.author?.login, !requested.contains(login) else { return nil }
                    switch review.state {
                    case "APPROVED": return WorkItemReviewer(login: login, verdict: .approved)
                    case "CHANGES_REQUESTED": return WorkItemReviewer(login: login, verdict: .changesRequested)
                    default: return nil
                    }
                }
                result[pull.number] = requested.map { WorkItemReviewer(login: $0, verdict: .pending) } + given
            }
            cursor = page.pageInfo.hasNextPage ? page.pageInfo.endCursor : nil
        } while cursor != nil
        return result
    }

    /// The items GitHub shows as linked: the issues a pull request closes, or the pull requests that close an issue.
    private func linkedItems(_ id: WorkItemID) async throws -> [WorkItemReference] {
        let nodes = "nodes { number title repository { nameWithOwner } }"
        let query = """
        query($owner: String!, $name: String!, $number: Int!) {
          repository(owner: $owner, name: $name) {
            issueOrPullRequest(number: $number) {
              ... on Issue { linked: closedByPullRequestsReferences(first: 50, includeClosedPrs: true) { \(nodes) } }
              ... on PullRequest { linked: closingIssuesReferences(first: 50) { \(nodes) } }
            }
          }
        }
        """
        let response = try await graphQL(LinkedItemsDTO.self, query: query, id: id)
        return (response.data.repository?.issueOrPullRequest?.linked?.nodes ?? []).map {
            WorkItemReference(repository: $0.repository.nameWithOwner, number: $0.number, title: $0.title)
        }
    }

    // MARK: - HTTP through gh

    /// Runs a query about one item with the variables `owner`, `name`, and `number`.
    func graphQL<T: Decodable>(_ type: T.Type, query: String, id: WorkItemID) async throws -> T {
        try await graphQL(type, query: query, repository: id.repository, variables: [:], number: id.number)
    }

    /// Runs a query with the variables `owner` and `name`, and others if given.
    func graphQL<T: Decodable>(
        _ type: T.Type, query: String, repository: String, variables: [String: String], number: Int? = nil
    ) async throws -> T {
        let parts = repository.split(separator: "/").map(String.init)
        guard parts.count == 2 else { throw GitHubAPIError.notFound }
        var arguments = ["graphql", "-f", "query=\(query)", "-f", "owner=\(parts[0])", "-f", "name=\(parts[1])"]
        if let number { arguments += ["-F", "number=\(number)"] }
        for (name, value) in variables { arguments += ["-f", "\(name)=\(value)"] }
        return try decode(type, from: await api(arguments))
    }

    func fetchJSON<T: Decodable>(_ type: T.Type, path: String) async throws -> T {
        try decode(type, from: await api([path]))
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try Self.decoder().decode(type, from: data)
        } catch {
            throw GitHubAPIError.server("Unexpected response from GitHub.")
        }
    }

    func paginated<T: Decodable>(_ basePath: String) async throws -> [T] {
        var results: [T] = []
        let separator = basePath.contains("?") ? "&" : "?"
        var page = 1
        while true {
            let path = "\(basePath)\(separator)per_page=100&page=\(page)"
            let batch: [T] = try await fetchJSON([T].self, path: path)
            results.append(contentsOf: batch)
            if batch.count < 100 { break }
            page += 1
        }
        return results
    }

    func api(_ arguments: [String]) async throws -> Data {
        guard let executable = await locateExecutable() else {
            throw GitHubAPIError.notInstalled
        }
        let result = await ProcessRunner.run(executable, ["api", "-i"] + arguments)
        let response = Self.parseHTTPResponse(result.standardOutput)

        if let response, (200..<300).contains(response.status) {
            return response.body
        }

        let stderr = result.standardError.lowercased()
        let bodyText = response.map { String(decoding: $0.body, as: UTF8.self).lowercased() } ?? ""
        let combined = stderr + " " + bodyText

        if let response {
            let remaining = response.headers["x-ratelimit-remaining"].flatMap(Int.init)
            let reset = response.headers["x-ratelimit-reset"].flatMap(TimeInterval.init)
            if (response.status == 403 || response.status == 429),
               remaining == 0 || combined.contains("rate limit") || combined.contains("rate-limit") {
                let until = reset.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(60)
                throw GitHubAPIError.rateLimited(until: until)
            }
            if Self.isOffline(combined) { throw GitHubAPIError.offline }
            if response.status == 401 { throw GitHubAPIError.unauthorized }
            if response.status == 404 { throw GitHubAPIError.notFound }
            throw GitHubAPIError.server(Self.message(from: response))
        }

        if Self.isOffline(combined) || result.launchFailed { throw GitHubAPIError.offline }
        if result.exitCode == 4 || combined.contains("auth login") || combined.contains("not logged") {
            throw GitHubAPIError.unauthorized
        }
        if combined.contains("not found") || combined.contains("http 404") {
            throw GitHubAPIError.notFound
        }
        let message = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        throw GitHubAPIError.server(message.isEmpty ? "GitHub request failed." : message)
    }

    /// GitHub's own explanation, such as "Validation Failed: No commits between main and fix".
    private static func message(from response: HTTPResponse) -> String {
        struct Payload: Decodable {
            struct Detail: Decodable {
                let message: String?

                init(from decoder: Decoder) throws {
                    if let text = try? decoder.singleValueContainer().decode(String.self) {
                        message = text
                        return
                    }
                    let fields = try? [String: String](from: decoder)
                    // Some errors only name the field and what is wrong with it.
                    message = fields?["message"] ?? fields?["field"].map { "\($0): \(fields?["code"] ?? "invalid")" }
                }
            }
            let message: String
            let errors: [Detail]?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: response.body) else {
            return "GitHub API error (HTTP \(response.status))."
        }
        let details = (payload.errors ?? []).compactMap(\.message)
        return details.isEmpty ? payload.message : "\(payload.message): \(details.joined(separator: ", "))"
    }

    private static func isOffline(_ text: String) -> Bool {
        let markers = [
            "no such host", "network is unreachable", "could not resolve host",
            "not connected to the internet", "offline", "timed out", "timeout",
            "connection refused", "cannot connect to host", "nodename nor servname",
            "tls handshake", "network connection was lost",
        ]
        return markers.contains { text.contains($0) }
    }

    private struct HTTPResponse {
        let status: Int
        let headers: [String: String]
        let body: Data
    }

    private static func parseHTTPResponse(_ output: String) -> HTTPResponse? {
        let normalized = output.replacingOccurrences(of: "\r\n", with: "\n")
        guard let separator = normalized.range(of: "\n\n") else { return nil }
        let head = String(normalized[..<separator.lowerBound])
        let body = String(normalized[separator.upperBound...])
        let lines = head.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let statusLine = lines.first else { return nil }
        let statusParts = statusLine.split(separator: " ")
        guard statusParts.count >= 2, let status = Int(statusParts[1]) else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return HTTPResponse(status: status, headers: headers, body: Data(body.utf8))
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(string)")
        }
        return decoder
    }
}

/// Obtains an API token from `gh auth token`.
public struct GhTokenProvider: GitHubTokenProvider {
    public init() {}

    public func token(executablePath: String) async -> GitHubToken? {
        let output = await ProcessRunner.run(executablePath, ["auth", "token"])
        guard output.exitCode == 0 else { return nil }
        let value = output.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : GitHubToken(value)
    }
}

// MARK: - Wire models

private struct LoginUser: Decodable {
    let login: String?
}

private struct TeamDTO: Decodable {
    let slug: String
}

private struct LabelDTO: Decodable {
    let name: String
    let color: String?
}

private struct MilestoneDTO: Decodable {
    let title: String?
}

private struct PullRequestMarker: Decodable {}

private struct PullBranchDTO: Decodable {
    struct Repo: Decodable { let fullName: String }
    /// Missing if the fork was deleted.
    let repo: Repo?
    let ref: String
    let sha: String?
}

private struct IssueListItem: Decodable {
    let number: Int
    let title: String
    let state: String
    let user: LoginUser?
    let labels: [LabelDTO]
    let updatedAt: Date
    let comments: Int?
    let pullRequest: PullRequestMarker?
}

private struct PullListItem: Decodable {
    let number: Int
    let title: String
    let state: String
    let user: LoginUser?
    let labels: [LabelDTO]
    let updatedAt: Date
    let mergedAt: Date?
    let head: PullBranchDTO
    let base: PullBranchDTO
}

private struct IssueDetailDTO: Decodable {
    let number: Int
    let title: String
    let state: String
    let user: LoginUser?
    let body: String?
    let createdAt: Date
    let updatedAt: Date
    let labels: [LabelDTO]
    let assignees: [LoginUser]?
    let milestone: MilestoneDTO?
    let htmlUrl: String?
    let pullRequest: PullRequestMarker?
}

private struct PullDetailDTO: Decodable {
    let number: Int
    let title: String
    let state: String
    let merged: Bool?
    let mergedAt: Date?
    let user: LoginUser?
    let body: String?
    let createdAt: Date
    let updatedAt: Date
    let labels: [LabelDTO]
    let assignees: [LoginUser]?
    let milestone: MilestoneDTO?
    let requestedReviewers: [LoginUser]?
    let requestedTeams: [TeamDTO]?
    let head: PullBranchDTO
    let base: PullBranchDTO
    let htmlUrl: String?
}

private struct CommentDTO: Decodable {
    let id: Int
    let user: LoginUser?
    let body: String?
    let createdAt: Date

    var comment: WorkItemComment {
        WorkItemComment(id: String(id), author: user?.login ?? "unknown", body: body ?? "", createdAt: createdAt)
    }
}

/// A comment on a line of a pull request's diff.
private struct ReviewCommentDTO: Decodable {
    let id: Int
    let user: LoginUser?
    let body: String
    let createdAt: Date
    let path: String
    let line: Int?

    var comment: WorkItemComment {
        WorkItemComment(
            id: "code-\(id)",
            author: user?.login ?? "unknown",
            body: body,
            createdAt: createdAt,
            location: line.map { "\(path):\($0)" } ?? path
        )
    }
}

private struct ReviewStatesDTO: Decodable {
    struct Payload: Decodable { let repository: Repository }
    struct Repository: Decodable { let pullRequests: Page }
    struct Page: Decodable {
        struct Info: Decodable {
            let hasNextPage: Bool
            let endCursor: String?
        }
        let pageInfo: Info
        let nodes: [PullRequest]
    }
    struct PullRequest: Decodable {
        struct Requests: Decodable { let nodes: [Request] }
        struct Request: Decodable { let requestedReviewer: Reviewer? }
        struct Reviewer: Decodable {
            let login: String?
            let slug: String?
        }
        struct Reviews: Decodable { let nodes: [Review] }
        struct Review: Decodable {
            let state: String
            let author: LoginUser?
        }
        let number: Int
        let reviewRequests: Requests
        let latestOpinionatedReviews: Reviews
    }
    let data: Payload
}

private struct LinkedItemsDTO: Decodable {
    struct Payload: Decodable { let repository: Repository? }
    struct Repository: Decodable { let issueOrPullRequest: Item? }
    struct Item: Decodable { let linked: Connection? }
    struct Connection: Decodable { let nodes: [Node] }
    struct Node: Decodable {
        struct Owner: Decodable { let nameWithOwner: String }
        let number: Int
        let title: String
        let repository: Owner
    }
    let data: Payload
}

private struct ReviewDTO: Decodable {
    let id: Int
    let user: LoginUser?
    let state: String
    let body: String?
    let submittedAt: Date?

    /// The text written with the review, if any.
    var comment: WorkItemComment? {
        guard let body, !body.isEmpty, let submittedAt else { return nil }
        return WorkItemComment(id: "review-\(id)", author: user?.login ?? "unknown", body: body, createdAt: submittedAt)
    }
}

private struct CommitAuthorDTO: Decodable {
    let name: String?
    let date: Date?
}

private struct CommitInnerDTO: Decodable {
    let message: String
    let author: CommitAuthorDTO?
    let committer: CommitAuthorDTO?
}

private struct CommitDTO: Decodable {
    let sha: String
    let commit: CommitInnerDTO
    let author: LoginUser?
}

private struct FileDTO: Decodable {
    let filename: String
    let additions: Int
    let deletions: Int
    let patch: String?
}

private struct CheckRunDTO: Decodable {
    let name: String
    let status: String
    let conclusion: String?
    let htmlUrl: String?
}

private struct CheckRunsDTO: Decodable {
    let checkRuns: [CheckRunDTO]
}

private struct CombinedStatusDTO: Decodable {
    struct Status: Decodable {
        let context: String
        let state: String
        let targetUrl: String?
    }
    let statuses: [Status]
}
