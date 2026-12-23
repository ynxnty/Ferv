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
