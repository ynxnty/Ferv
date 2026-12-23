import Domain
import Foundation
import GitHubClient
import Testing

private func makeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ferv-github-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writeExecutable(_ script: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try script.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

@Test func connectsThroughGhFoundInHomebrewWhenFinderPathIsMinimal() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let homebrew = root.appendingPathComponent("homebrew/bin")
    let gh = homebrew.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "api" ] && [ "$2" = "user" ]; then
        echo "octocat"
        exit 0
    fi
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": "/usr/bin:/bin"],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: [homebrew]
    )

    #expect(await client.locateExecutable() == gh.path)
    #expect(await client.connection() == .connected(username: "octocat"))
}

@Test func reportsNotInstalledWhenGhCannotBeFound() async {
    let client = GitHubClient(
        environment: ["PATH": ""],
        homeDirectory: URL(fileURLWithPath: "/nonexistent-home"),
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable() == nil)
    #expect(await client.connection() == .notInstalled)
    #expect(await client.token() == nil)
}

@Test func reportsNotLoggedInWhenGhFailsToAuthenticate() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    echo "To get started with GitHub CLI, please run: gh auth login" >&2
    exit 4
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.connection() == .notLoggedIn)
}

@Test func readsTheSavedUsernameWithoutCallingTheNetwork() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "config" ] && [ "$2" = "get" ]; then
        echo "octocat"
        exit 0
    fi
    echo "network is unreachable" >&2
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.connection() == .connected(username: "octocat"))
}

@Test func reportsUnavailableWhenGhCannotReachGitHub() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    echo "dial tcp: lookup api.github.com: no such host" >&2
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.connection() == .unavailable)
}

@Test func findsGhInLocalBinWhenPathIsMinimal() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let home = root.appendingPathComponent("home")
    let gh = home.appendingPathComponent(".local/bin/gh")
    try writeExecutable("#!/bin/sh\necho octocat\n", to: gh)

    let client = GitHubClient(
        environment: ["PATH": "/usr/bin:/bin"],
        homeDirectory: home,
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable() == gh.path)
}

@Test func tokenComesFromGhAuthTokenWithoutLeakingInText() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "auth" ] && [ "$2" = "token" ]; then
        echo "gho_secret_token_value"
        exit 0
    fi
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    let token = await client.token()
    #expect(token?.rawValue == "gho_secret_token_value")
    #expect(!String(describing: token).contains("gho_secret_token_value"))
    #expect(!String(reflecting: token).contains("gho_secret_token_value"))
}

@Test func looksUpAnExistingGitHubRepository() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "api" ] && [ "$2" = "repos/acme/web" ]; then
        echo "Acme/Web"
        exit 0
    fi
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.lookupRepository("acme/web") == .found(fullName: "Acme/Web"))
}

@Test func reportsWhenAGitHubRepositoryDoesNotExist() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.lookupRepository("acme/missing") == .notFound)
}

@Test func reportsRepositoryLookupUnavailableWhenAuthenticationFailed() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    echo "To get started with GitHub CLI, please run: gh auth login" >&2
    exit 4
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.lookupRepository("acme/web") == .unavailable)
}

@Test func readsTheOpenItemCountForARepository() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "api" ] && [ "$2" = "repos/acme/web" ]; then
        echo "7"
        exit 0
    fi
    exit 1
    """, to: gh)

    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    #expect(await client.openItemCount("acme/web") == 7)
}

@Test func tokenProviderCanBeSwappedWithoutChangingTheClient() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("#!/bin/sh\nexit 1\n", to: gh)
    let provider = FakeTokenProvider(token: GitHubToken("injected-token"))
    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: [],
        tokenProvider: provider
    )

    let token = await client.token()

    #expect(token?.rawValue == "injected-token")
    #expect(await provider.recordedPaths() == [gh.path])
}

private actor FakeTokenProvider: GitHubTokenProvider {
    let token: GitHubToken?
    private var paths: [String] = []

    init(token: GitHubToken?) {
        self.token = token
    }

    func recordedPaths() -> [String] { paths }

    func token(executablePath: String) async -> GitHubToken? {
        paths.append(executablePath)
        return token
    }
}

// MARK: - Work item fixtures

private func writeFixture(_ name: String, _ contents: String, in directory: URL) throws -> String {
    let url = directory.appendingPathComponent(name)
    try contents.write(to: url, atomically: true, encoding: .utf8)
    return url.path
}

private func makeFixtureClient(
    directory: URL,
    _ fixtures: [(path: String, file: String, json: String)],
    status: String = "200 OK"
) throws -> GitHubClient {
    let fixtureDirectory = directory.appendingPathComponent("fixtures")
    try FileManager.default.createDirectory(at: fixtureDirectory, withIntermediateDirectories: true)
    var caseLines: [String] = []
    for fixture in fixtures {
        let file = try writeFixture(fixture.file, fixture.json, in: fixtureDirectory)
        caseLines.append("  \"\(fixture.path)\") respond '\(file)' ;;")
    }
    let bin = directory.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    let script = """
    #!/bin/sh
    respond() {
      printf 'HTTP/2.0 \(status)\\r\\nX-RateLimit-Remaining: 100\\r\\nX-RateLimit-Reset: 2000000000\\r\\nContent-Type: application/json\\r\\n\\r\\n'
      cat "$1"
    }
    path="${3%%\\?*}"
    case "$path" in
    \(caseLines.joined(separator: "\n"))
      *) echo "unexpected endpoint: $3" >&2; exit 1 ;;
    esac
    """
    try writeExecutable(script, to: gh)
    return GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: directory.appendingPathComponent("home"),
        homebrewDirectories: []
    )
}

@Test func fetchesIssuesAndPullRequestsTogether() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let issues = """
    [
      {"number":3,"title":"Bug report","state":"open","user":{"login":"alice"},"labels":[{"name":"bug","color":"d73a4a"}],"updated_at":"2026-12-20T10:00:00Z","comments":2},
      {"number":7,"title":"Fix auth","state":"closed","user":{"login":"bob"},"labels":[],"updated_at":"2026-12-21T11:00:00Z","comments":1,"pull_request":{"url":"https://api.github.com/repos/acme/web/pulls/7"}},
      {"number":8,"title":"WIP","state":"open","user":{"login":"carol"},"labels":[{"name":"ui"}],"updated_at":"2026-12-22T12:00:00Z","comments":0,"pull_request":{"url":"https://api.github.com/repos/acme/web/pulls/8"}}
    ]
    """
    let pulls = """
    [
      {"number":7,"title":"Fix auth","state":"closed","user":{"login":"bob"},"labels":[],"updated_at":"2026-12-21T11:00:00Z","merged_at":"2026-12-21T12:00:00Z","head":{"ref":"fix/auth","sha":"aaa"},"base":{"ref":"main","sha":"bbb"}},
      {"number":8,"title":"WIP","state":"open","user":{"login":"carol"},"labels":[{"name":"ui"}],"updated_at":"2026-12-22T12:00:00Z","merged_at":null,"head":{"ref":"wip","sha":"ccc"},"base":{"ref":"main","sha":"bbb"}}
    ]
    """
    let client = try makeFixtureClient(directory: root, [
        (path: "repos/acme/web/issues", file: "issues.json", json: issues),
        (path: "repos/acme/web/pulls", file: "pulls.json", json: pulls),
        (path: "graphql", file: "reviews.json", json: """
        {"data":{"repository":{"pullRequests":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"number":8,
        "reviewRequests":{"nodes":[{"requestedReviewer":{"login":"carol"}},{"requestedReviewer":{"slug":"design"}},{"requestedReviewer":null}]},
        "latestOpinionatedReviews":{"nodes":[{"state":"APPROVED","author":{"login":"dave"}},{"state":"CHANGES_REQUESTED","author":{"login":"carol"}}]}}]}}}}
        """),
    ])

    let items = try await client.fetchWorkItems(in: "acme/web")

    #expect(items.count == 3)
    let issue = items.first { $0.id.number == 3 }
    #expect(issue?.kind == .issue)
    #expect(issue?.state == .open)
    #expect(issue?.author == "alice")
    #expect(issue?.commentCount == 2)
    #expect(issue?.labels == [WorkItemLabel(name: "bug", color: "d73a4a")])

    let merged = items.first { $0.id.number == 7 }
    #expect(merged?.kind == .pullRequest)
    #expect(merged?.state == .merged)
    #expect(merged?.sourceBranch == "fix/auth")
    #expect(merged?.targetBranch == "main")

    let openPR = items.first { $0.id.number == 8 }
    #expect(openPR?.state == .open)
    #expect(openPR?.reviewers == [
        WorkItemReviewer(login: "carol", verdict: .pending), WorkItemReviewer(login: "design", verdict: .pending),
        WorkItemReviewer(login: "dave", verdict: .approved),
    ])
    #expect(openPR?.labels.map(\.name) == ["ui"])
}

@Test func itemsRepeatedAcrossPagesAreListedOnce() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let issue = """
    {"number":7,"title":"Fix","state":"open","user":{"login":"bob"},"labels":[],"updated_at":"2026-12-22T10:00:00Z","pull_request":{}}
    """
    let pull = """
    {"number":7,"title":"Fix","state":"open","user":{"login":"bob"},"labels":[],"updated_at":"2026-12-22T10:00:00Z","head":{"ref":"fix"},"base":{"ref":"main"}}
    """
    let client = try makeFixtureClient(directory: root, [
        (path: "repos/acme/web/issues", file: "issues.json", json: "[\(issue),\(issue)]"),
        (path: "repos/acme/web/pulls", file: "pulls.json", json: "[\(pull),\(pull)]"),
        (path: "graphql", file: "reviews.json", json: """
        {"data":{"repository":{"pullRequests":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}}}
        """),
    ])

    #expect(try await client.fetchWorkItems(in: "acme/web").map(\.id.number) == [7])
}

@Test func fetchesAnIssueWithCommentsAndLinkedItems() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let issue = """
    {"number":4,"title":"Crash on start","state":"open","user":{"login":"alice"},"body":"## Steps\\n\\n- [ ] fix","created_at":"2026-12-20T10:00:00Z","updated_at":"2026-12-21T10:00:00Z","labels":[{"name":"bug","color":"d73a4a"}],"assignees":[{"login":"bob"}],"milestone":{"title":"v1"},"html_url":"https://github.com/acme/web/issues/4"}
    """
    let comments = """
    [{"id":99,"user":{"login":"carol"},"body":"Looks good","created_at":"2026-12-21T11:00:00Z"}]
    """
    let linked = """
    {"data":{"repository":{"issueOrPullRequest":{"linked":{"nodes":[{"number":7,"title":"Related","repository":{"nameWithOwner":"acme/api"}}]}}}}}
    """
    let client = try makeFixtureClient(directory: root, [
        (path: "repos/acme/web/issues/4", file: "issue.json", json: issue),
        (path: "repos/acme/web/issues/4/comments", file: "comments.json", json: comments),
        (path: "graphql", file: "linked.json", json: linked),
    ])

    let detail = try await client.fetchWorkItemDetail(WorkItemID(repository: "acme/web", number: 4))

    #expect(detail.kind == .issue)
    #expect(detail.title == "Crash on start")
    #expect(detail.body == "## Steps\n\n- [ ] fix")
    #expect(detail.assignees == [WorkItemPerson(login: "bob")])
    #expect(detail.milestone == "v1")
    #expect(detail.labels == [WorkItemLabel(name: "bug", color: "d73a4a")])
    #expect(detail.comments.map(\.author) == ["carol"])
    #expect(detail.comments.first?.body == "Looks good")
    #expect(detail.linkedItems == [WorkItemReference(repository: "acme/api", number: 7, title: "Related")])
    #expect(detail.url == "https://github.com/acme/web/issues/4")
    #expect(detail.ciStatus == .none)
}

@Test func fetchesPullRequestChecksReviewsCommitsAndFiles() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let pull = """
    {"number":7,"title":"Fix auth","state":"open","merged":false,"merged_at":null,"user":{"login":"bob"},"body":"Closes #4","created_at":"2026-12-20T10:00:00Z","updated_at":"2026-12-21T10:00:00Z","labels":[],"assignees":[{"login":"bob"}],"milestone":null,"requested_reviewers":[{"login":"carol"}],"head":{"ref":"fix/auth","sha":"abc123","repo":{"full_name":"bob/web"}},"base":{"ref":"main","sha":"def456","repo":{"full_name":"acme/web"}},"html_url":"https://github.com/acme/web/pull/7"}
    """
    let comments = """
    [{"id":1,"user":{"login":"alice"},"body":"Please fix","created_at":"2026-12-21T11:00:00Z"}]
    """
    let linked = """
    {"data":{"repository":{"issueOrPullRequest":{"linked":{"nodes":[{"number":4,"title":"Crash","repository":{"nameWithOwner":"acme/web"}}]}}}}}
    """
    let reviewComments = """
    [{"id":5,"user":{"login":"erin"},"body":"Rename this","created_at":"2026-12-22T10:30:00Z","path":"src/auth.ts","line":2}]
    """
    let reviews = """
    [
      {"id":1,"user":{"login":"dave"},"state":"APPROVED","submitted_at":"2026-12-22T10:00:00Z"},
      {"id":2,"user":{"login":"dave"},"state":"CHANGES_REQUESTED","submitted_at":"2026-12-22T09:00:00Z"},
      {"id":3,"user":{"login":"dave"},"state":"COMMENTED","submitted_at":"2026-12-22T12:00:00Z"},
      {"id":4,"user":{"login":"bob"},"state":"COMMENTED","submitted_at":"2026-12-22T12:30:00Z"},
      {"id":5,"user":{"login":"carol"},"state":"APPROVED","submitted_at":"2026-12-20T12:00:00Z"},
      {"id":6,"user":{"login":"erin"},"state":"CHANGES_REQUESTED","body":"Needs work","submitted_at":"2026-12-22T11:00:00Z"}
    ]
    """
    let commits = """
    [{"sha":"1111111aaaa","commit":{"message":"feat: fix\\n\\nmore","author":{"name":"Bob","date":"2026-12-20T10:00:00Z"}},"author":{"login":"bob"}}]
    """
    let files = """
    [
      {"filename":"src/auth.ts","additions":2,"deletions":1,"patch":"@@ -1,2 +1,3 @@\\n line\\n-old\\n+new\\n+new2"},
      {"filename":"assets/logo.png","additions":0,"deletions":0}
    ]
    """
    let checks = """
    {"total_count":2,"check_runs":[{"name":"build","status":"completed","conclusion":"success"},{"name":"test","status":"completed","conclusion":"failure","html_url":"https://github.com/acme/web/runs/1"}]}
    """
    let status = """
    {"state":"pending","total_count":1,"statuses":[{"context":"deploy","state":"pending","target_url":null}]}
    """
    let issueViewOfPull = """
    {"number":7,"title":"Fix auth","state":"open","user":{"login":"bob"},"body":"Closes #4","created_at":"2026-12-20T10:00:00Z","updated_at":"2026-12-21T10:00:00Z","labels":[],"pull_request":{"url":"https://api.github.com/repos/acme/web/pulls/7"}}
    """
    let client = try makeFixtureClient(directory: root, [
        (path: "repos/acme/web/issues/7", file: "issue7.json", json: issueViewOfPull),
        (path: "repos/acme/web/pulls/7", file: "pull.json", json: pull),
        (path: "repos/acme/web/issues/7/comments", file: "comments.json", json: comments),
        (path: "graphql", file: "linked.json", json: linked),
        (path: "repos/acme/web/pulls/7/comments", file: "review-comments.json", json: reviewComments),
        (path: "repos/acme/web/pulls/7/reviews", file: "reviews.json", json: reviews),
        (path: "repos/acme/web/pulls/7/commits", file: "commits.json", json: commits),
        (path: "repos/acme/web/pulls/7/files", file: "files.json", json: files),
        (path: "repos/acme/web/commits/abc123/check-runs", file: "checks.json", json: checks),
        (path: "repos/acme/web/commits/abc123/status", file: "status.json", json: status),
    ])

    let detail = try await client.fetchWorkItemDetail(WorkItemID(repository: "acme/web", number: 7))

    #expect(detail.kind == .pullRequest)
    #expect(detail.state == .open)
    #expect(detail.sourceBranch == "fix/auth")
    #expect(detail.targetBranch == "main")
    #expect(detail.isFromFork)
    #expect(detail.headSHA == "abc123")
    #expect(detail.ciStatus == .failed)
    #expect(detail.checks == [
        WorkItemCheck(name: "build", status: .passed),
        WorkItemCheck(name: "test", status: .failed, url: "https://github.com/acme/web/runs/1"),
        WorkItemCheck(name: "deploy", status: .running),
    ])
    #expect(detail.comments.map(\.body) == ["Please fix", "Rename this", "Needs work"])
    #expect(detail.comments.map(\.location) == [nil, "src/auth.ts:2", nil])
    #expect(detail.linkedItems == [WorkItemReference(repository: "acme/web", number: 4, title: "Crash")])
    #expect(detail.reviewers == [
        WorkItemReviewer(login: "carol", verdict: .pending),
        WorkItemReviewer(login: "dave", verdict: .approved),
        WorkItemReviewer(login: "erin", verdict: .changesRequested),
    ])
    #expect(detail.commits.count == 1)
    #expect(detail.commits.first?.sha == "1111111aaaa")
    #expect(detail.commits.first?.summary == "feat: fix")
    #expect(detail.commits.first?.author == "bob")
    #expect(detail.files.count == 2)
    #expect(detail.files[0].path == "src/auth.ts")
    #expect(detail.files[0].patch?.contains("+new") == true)
    #expect(detail.files[1].path == "assets/logo.png")
    #expect(detail.files[1].patch == nil)
}

@Test func reportsTheRateLimitResetTime() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    printf 'HTTP/2.0 403 Forbidden\\r\\nX-RateLimit-Remaining: 0\\r\\nX-RateLimit-Reset: 2000000000\\r\\nContent-Type: application/json\\r\\n\\r\\n'
    printf '{"message":"API rate limit exceeded"}'
    exit 1
    """, to: gh)
    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    do {
        _ = try await client.fetchWorkItems(in: "acme/web")
        Issue.record("Expected rate limit error")
    } catch let error as GitHubAPIError {
        #expect(error == .rateLimited(until: Date(timeIntervalSince1970: 2_000_000_000)))
    }
}

@Test func reportsOfflineWhenGitHubCannotBeReached() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let gh = bin.appendingPathComponent("gh")
    try writeExecutable("""
    #!/bin/sh
    echo "dial tcp: lookup api.github.com: no such host" >&2
    exit 1
    """, to: gh)
    let client = GitHubClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        homebrewDirectories: []
    )

    do {
        _ = try await client.fetchWorkItems(in: "acme/web")
        Issue.record("Expected offline error")
    } catch let error as GitHubAPIError {
        #expect(error == .offline)
    }
}

/// A `gh` that records its arguments, one per line, and answers with a fixed response.
private func makeRecordingClient(directory: URL, status: String, body: String) throws -> (GitHubClient, URL) {
    let bin = directory.appendingPathComponent("bin")
    let log = directory.appendingPathComponent("arguments")
    let response = try writeFixture("response.json", body, in: directory)
    try writeExecutable("""
    #!/bin/sh
    for argument in "$@"; do printf '%s\\n--\\n' "$argument" >> '\(log.path)'; done
    printf 'HTTP/2.0 \(status)\\r\\nContent-Type: application/json\\r\\n\\r\\n'
    cat '\(response)'
    """, to: bin.appendingPathComponent("gh"))
    let client = GitHubClient(environment: ["PATH": bin.path], homeDirectory: directory, homebrewDirectories: [])
    return (client, log)
}

private func recordedArguments(_ log: URL) throws -> [String] {
    try String(contentsOf: log, encoding: .utf8).components(separatedBy: "\n--\n").dropLast()
}

@Test func createsAPullRequestWithTheTextAsWritten() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "201 Created", body: #"{"number":12}"#)

    let number = try await client.createPullRequest(
        NewPullRequest(title: "@file Fix", body: "Closes #4\n\n\"quoted\" $HOME", source: "fix/a", target: "main"), in: "acme/web"
    )

    #expect(number == 12)
    #expect(try recordedArguments(log) == [
        "api", "-i", "repos/acme/web/pulls", "--method", "POST", "--raw-field", "title=@file Fix",
        "--raw-field", "body=Closes #4\n\n\"quoted\" $HOME", "--raw-field", "head=fix/a", "--raw-field", "base=main",
    ])
}

@Test func passesOnGitHubsExplanationWhenItRefuses() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, _) = try makeRecordingClient(
        directory: root, status: "422 Unprocessable Entity",
        body: #"{"message":"Validation Failed","errors":[{"code":"custom","message":"No commits between main and fix/a"}]}"#
    )

    await #expect(throws: GitHubAPIError.server("Validation Failed: No commits between main and fix/a")) {
        _ = try await client.createPullRequest(NewPullRequest(title: "T", body: "", source: "fix/a", target: "main"), in: "acme/web")
    }
}

@Test func findsTheOpenPullRequestOfABranch() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "200 OK", body: #"[{"number":7}]"#)

    #expect(try await client.openPullRequest(from: "fix/a&b#1", in: "acme/web") == 7)
    #expect(try recordedArguments(log).last == "repos/acme/web/pulls?state=open&head=acme%3Afix/a%26b%231")
}

@Test func postsACommentAsWritten() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "201 Created", body: "{}")
    try await client.addComment("- [ ] @alice \"x\"\n$HOME", to: WorkItemID(repository: "acme/web", number: 4))
    #expect(try recordedArguments(log) == [
        "api", "-i", "repos/acme/web/issues/4/comments", "--method", "POST", "--raw-field", "body=- [ ] @alice \"x\"\n$HOME",
    ])
}

@Test func checkingATaskKeepsEditsMadeOnGitHub() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    // Somebody added a line since the item was shown.
    let (client, log) = try makeRecordingClient(directory: root, status: "200 OK", body: #"{"body":"New line\n- [ ] test"}"#)
    let id = WorkItemID(repository: "acme/web", number: 4)

    try await client.setTask(MarkdownTask(line: 0, text: "test"), done: true, in: id)
    #expect(try recordedArguments(log).suffix(5) == [
        "repos/acme/web/issues/4", "--method", "PATCH", "--raw-field", "body=New line\n- [x] test",
    ])

    let writes = try recordedArguments(log).filter { $0 == "PATCH" }.count
    await #expect(throws: GitHubAPIError.taskNotFound) {
        try await client.setTask(MarkdownTask(line: 0, text: "removed"), done: true, in: id)
    }
    try await client.setTask(MarkdownTask(line: 1, text: "test"), done: false, in: id)
    #expect(try recordedArguments(log).filter { $0 == "PATCH" }.count == writes)
}

@Test func submitsReviews() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "200 OK", body: "{}")
    let id = WorkItemID(repository: "acme/web", number: 7)

    try await client.submitReview(.approve(comment: ""), commit: "abc", on: id)
    try await client.submitReview(.requestChanges(comment: "Add a test"), commit: nil, on: id)

    let start = ["api", "-i", "repos/acme/web/pulls/7/reviews", "--method", "POST", "--raw-field"]
    #expect(try recordedArguments(log) == start + ["event=APPROVE", "--raw-field", "commit_id=abc"]
        + start + ["event=REQUEST_CHANGES", "--raw-field", "body=Add a test"])
}

@Test func createsAnIssue() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "201 Created", body: #"{"number":20}"#)
    #expect(try await client.createIssue(title: "Crash", body: "Steps\n- one", in: "acme/web") == 20)
    #expect(try recordedArguments(log) == [
        "api", "-i", "repos/acme/web/issues", "--method", "POST", "--raw-field", "title=Crash", "--raw-field", "body=Steps\n- one",
    ])
}

@Test func namesTheFieldWhenGitHubGivesNoExplanation() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, _) = try makeRecordingClient(
        directory: root, status: "422 Unprocessable Entity",
        body: #"{"message":"Validation Failed","errors":[{"resource":"PullRequest","field":"head","code":"invalid"}],"status":"422"}"#
    )
    await #expect(throws: GitHubAPIError.server("Validation Failed: head: invalid")) {
        _ = try await client.createPullRequest(NewPullRequest(title: "T", body: "", source: "gone", target: "main"), in: "acme/web")
    }
}

@Test(arguments: [
    ("CLEAN", nil, MergeBlocker?.none), ("UNSTABLE", nil, nil), ("UNKNOWN", nil, nil), ("DIRTY", nil, .conflicts), ("DRAFT", nil, .draft),
    ("BEHIND", nil, .behind), ("BLOCKED", nil, .rules), ("BLOCKED", "REVIEW_REQUIRED", .reviewRequired),
    ("BLOCKED", "CHANGES_REQUESTED", .changesRequested),
])
func readsWhetherAPullRequestCanBeMerged(state: String, review: String?, blocker: MergeBlocker?) async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let decision = review.map { "\"\($0)\"" } ?? "null"
    let json = """
    {"data":{"repository":{"mergeCommitAllowed":false,"squashMergeAllowed":true,"rebaseMergeAllowed":true,\
    "pullRequest":{"mergeStateStatus":"\(state)","reviewDecision":\(decision)}}}}
    """
    _ = try makeRecordingClient(directory: root, status: "200 OK", body: json)
    let client = GitHubClient(
        environment: ["PATH": root.appendingPathComponent("bin").path], homeDirectory: root, homebrewDirectories: [],
        mergeStateDelay: .milliseconds(1)
    )
    let options = try await client.mergeOptions(for: WorkItemID(repository: "acme/web", number: 7))
    #expect(options == MergeOptions(methods: [.squash, .rebase], blocker: blocker))
}

@Test func mergesClosesAndReopens() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "200 OK", body: "{}")
    let id = WorkItemID(repository: "acme/web", number: 7)
    try await client.merge(id, method: .squash, commit: "abc")
    try await client.setOpen(false, id)
    try await client.setOpen(true, id)

    let patch = ["api", "-i", "repos/acme/web/issues/7", "--method", "PATCH", "--raw-field"]
    #expect(try recordedArguments(log) == [
        "api", "-i", "repos/acme/web/pulls/7/merge", "--method", "PUT", "--raw-field", "merge_method=squash", "--raw-field", "sha=abc",
    ] + patch + ["state=closed"] + patch + ["state=open"])
}

@Test(arguments: [
    (#"{"state":"open"}"#, WorkItemState.open), (#"{"state":"closed"}"#, .closed),
    (#"{"state":"closed","pull_request":{"merged_at":null}}"#, .closed),
    (#"{"state":"closed","pull_request":{"merged_at":"2026-01-02T03:04:05Z"}}"#, .merged),
])
func readsTheStateWithOneRequest(json: String, state: WorkItemState) async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (client, log) = try makeRecordingClient(directory: root, status: "200 OK", body: json)
    #expect(try await client.state(of: WorkItemID(repository: "acme/web", number: 7)) == state)
    #expect(try recordedArguments(log) == ["api", "-i", "repos/acme/web/issues/7"])
}
