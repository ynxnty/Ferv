import Domain
import Foundation

/// Implements Domain's GitHub protocol through the `gh` CLI.
public struct GitHubClient: GitHub {
    private let environment: [String: String]
    private let homeDirectory: URL
    private let homebrewDirectories: [URL]
    private let tokenProvider: any GitHubTokenProvider

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        homebrewDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ],
        tokenProvider: any GitHubTokenProvider = GhTokenProvider()
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.homebrewDirectories = homebrewDirectories
        self.tokenProvider = tokenProvider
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
                    targetBranch: pull?.base.ref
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
                targetBranch: pull.base.ref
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

        let comments: [CommentDTO] = try await paginated("repos/\(id.repository)/issues/\(id.number)/comments")
        let timeline = try await paginatedTimeline(repository: id.repository, number: id.number)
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
            linkedItems: linkedItems(from: timeline, excluding: id),
            comments: comments.map { comment in
                WorkItemComment(
                    id: String(comment.id),
                    author: comment.user?.login ?? "unknown",
                    body: comment.body ?? "",
                    createdAt: comment.createdAt
                )
            },
            url: issue.htmlUrl ?? ""
        )
    }

    private func fetchPullRequestDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        let pull = try await fetchJSON(PullDetailDTO.self, path: "repos/\(id.repository)/pulls/\(id.number)")
        async let commentsTask: [CommentDTO] = paginated("repos/\(id.repository)/issues/\(id.number)/comments")
        async let timelineTask = paginatedTimeline(repository: id.repository, number: id.number)
        async let reviewsTask: [ReviewDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/reviews")
        async let commitsTask: [CommitDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/commits")
        async let filesTask: [FileDTO] = paginated("repos/\(id.repository)/pulls/\(id.number)/files")

        let (checkRuns, combinedStatus): (CheckRunsDTO?, CombinedStatusDTO?)
        if let headSHA = pull.head.sha, !headSHA.isEmpty {
            (checkRuns, combinedStatus) = try await fetchCI(repository: id.repository, sha: headSHA)
        } else {
            (checkRuns, combinedStatus) = (nil, nil)
        }
        let comments = try await commentsTask
        let timeline = try await timelineTask
        let reviews = try await reviewsTask
        let commits = try await commitsTask
        let files = try await filesTask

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
            linkedItems: linkedItems(from: timeline, excluding: id),
            comments: comments.map { comment in
                WorkItemComment(
                    id: String(comment.id),
                    author: comment.user?.login ?? "unknown",
                    body: comment.body ?? "",
                    createdAt: comment.createdAt
                )
            },
            sourceBranch: pull.head.ref,
            targetBranch: pull.base.ref,
            url: pull.htmlUrl ?? "",
            ciStatus: ciStatus(checkRuns: checkRuns, combinedStatus: combinedStatus),
            reviewers: reviewers(
                from: pull.requestedReviewers ?? [],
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

    private func fetchCI(repository: String, sha: String) async throws -> (CheckRunsDTO?, CombinedStatusDTO?) {
        let checkRuns = try? await fetchJSON(CheckRunsDTO.self, path: "repos/\(repository)/commits/\(sha)/check-runs")
        let status = try? await fetchJSON(CombinedStatusDTO.self, path: "repos/\(repository)/commits/\(sha)/status")
        return (checkRuns, status)
    }

    private func ciStatus(checkRuns: CheckRunsDTO?, combinedStatus: CombinedStatusDTO?) -> WorkItemCIStatus {
        let runs = checkRuns?.checkRuns ?? []
        let combined = combinedStatus.flatMap { ($0.totalCount ?? 0) > 0 ? $0.state : nil }
        guard !runs.isEmpty || combined != nil else { return .none }

        let failedConclusions: Set<String> = [
            "failure", "timed_out", "cancelled", "action_required", "startup_failure", "error",
        ]
        if runs.contains(where: { run in run.conclusion.map(failedConclusions.contains) ?? false })
            || combined == "failure" || combined == "error" {
            return .failed
        }
        if runs.contains(where: { $0.status != "completed" }) || combined == "pending" {
            return .running
        }
        return .passed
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
                verdicts[login] = .pending
            default:
                // A comment does not withdraw an earlier verdict.
                verdicts[login] = verdicts[login] ?? .pending
            }
        }
        return order.compactMap { login in
            verdicts[login].map { WorkItemReviewer(login: login, verdict: $0) }
        }
    }

    private func linkedItems(from timeline: [TimelineDTO], excluding id: WorkItemID) -> [WorkItemReference] {
        var seen: Set<String> = []
        var items: [WorkItemReference] = []
        for event in timeline where event.event == "cross-referenced" {
            guard let source = event.source?.issue else { continue }
            let repository = repositoryName(from: source.repositoryUrl)
                ?? repositoryName(from: source.htmlUrl)
                ?? id.repository
            let reference = WorkItemReference(repository: repository, number: source.number, title: source.title)
            if reference.repository.caseInsensitiveCompare(id.repository) == .orderedSame && source.number == id.number {
                continue
            }
            if seen.insert(reference.id).inserted {
                items.append(reference)
            }
        }
        return items
    }

    private func repositoryName(from url: String?) -> String? {
        guard let url, let parsed = URL(string: url) else { return nil }
        let components = parsed.pathComponents.filter { $0 != "/" }
        guard components.count >= 2 else { return nil }
        return "\(components[components.count - 2])/\(components[components.count - 1])"
    }

    // MARK: - HTTP through gh

    private func fetchJSON<T: Decodable>(_ type: T.Type, path: String) async throws -> T {
        let data = try await api(path)
        do {
            return try Self.decoder().decode(type, from: data)
        } catch {
            throw GitHubAPIError.server("Unexpected response from GitHub.")
        }
    }

    private func paginated<T: Decodable>(_ basePath: String) async throws -> [T] {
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

    private func paginatedTimeline(repository: String, number: Int) async throws -> [TimelineDTO] {
        try await paginated("repos/\(repository)/issues/\(number)/timeline")
    }

    private func api(_ path: String) async throws -> Data {
        guard let executable = await locateExecutable() else {
            throw GitHubAPIError.notInstalled
        }
        let result = await ProcessRunner.run(executable, ["api", "-i", path])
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
            if response.status == 401 || response.status == 403 { throw GitHubAPIError.unauthorized }
            if response.status == 404 { throw GitHubAPIError.notFound }
            throw GitHubAPIError.server("GitHub API error (HTTP \(response.status)).")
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

private struct LabelDTO: Decodable {
    let name: String
    let color: String?
}

private struct MilestoneDTO: Decodable {
    let title: String?
}

private struct PullRequestMarker: Decodable {}

private struct PullBranchDTO: Decodable {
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
    let head: PullBranchDTO
    let base: PullBranchDTO
    let htmlUrl: String?
}

private struct CommentDTO: Decodable {
    let id: Int
    let user: LoginUser?
    let body: String?
    let createdAt: Date
}

private struct TimelineSourceIssue: Decodable {
    let number: Int
    let title: String?
    let repositoryUrl: String?
    let htmlUrl: String?
}

private struct TimelineSource: Decodable {
    let issue: TimelineSourceIssue?
}

private struct TimelineDTO: Decodable {
    let event: String?
    let source: TimelineSource?
}

private struct ReviewDTO: Decodable {
    let user: LoginUser?
    let state: String
    let submittedAt: Date?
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
    let status: String
    let conclusion: String?
}

private struct CheckRunsDTO: Decodable {
    let totalCount: Int?
    let checkRuns: [CheckRunDTO]?
}

private struct CombinedStatusDTO: Decodable {
    let state: String
    let totalCount: Int?
}
