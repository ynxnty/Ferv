import Domain
import Foundation
import RepositoryFeature
import Testing

private final class InMemoryRepositoryStore: RepositoryStore {
    var saved: RepositoryRegistry
    private(set) var saveCount = 0

    init(saved: RepositoryRegistry = RepositoryRegistry()) {
        self.saved = saved
    }

    func load() -> RepositoryRegistry { saved }

    func save(_ registry: RepositoryRegistry) {
        saved = registry
        saveCount += 1
    }
}

private actor FakeGit: Git {
    private var result: GitRepositoryCheck
    private var calls: [(path: String, slug: RepositorySlug)] = []

    init(result: GitRepositoryCheck) {
        self.result = result
    }

    func recordedCalls() -> [(path: String, slug: RepositorySlug)] { calls }

    func checkRepository(at path: String, expected: RepositorySlug) async -> GitRepositoryCheck {
        calls.append((path, expected))
        return result
    }
}

private actor FakeGitHub: GitHub {
    private var lookup: GitHubRepositoryLookup
    private var counts: [String: Int]

    init(lookup: GitHubRepositoryLookup = .found(fullName: "acme/web"), counts: [String: Int] = [:]) {
        self.lookup = lookup
        self.counts = counts
    }

    func locateExecutable() async -> String? { "/opt/homebrew/bin/gh" }
    func connection() async -> GitHubConnectionState { .connected(username: "octocat") }
    func token() async -> GitHubToken? { nil }
    func lookupRepository(_ fullName: String) async -> GitHubRepositoryLookup { lookup }
    func openItemCount(_ fullName: String) async -> Int? {
        counts.first { $0.key.caseInsensitiveCompare(fullName) == .orderedSame }?.value
    }
    func fetchWorkItems(in repository: String) async throws -> [WorkItemSummary] { [] }
    func fetchWorkItemDetail(_ id: WorkItemID) async throws -> WorkItemDetail {
        throw GitHubAPIError.notFound
    }
}

@MainActor
@Test func registersARepositoryAndPersistsTheSelection() async {
    let store = InMemoryRepositoryStore()
    let git = FakeGit(result: .valid(root: "/Users/dev/web"))
    let github = FakeGitHub(lookup: .found(fullName: "Acme/Web"))
    let model = RepositoryModel(store: store, git: git, github: github)

    let registered = await model.register(input: "https://github.com/acme/web.git", localPath: "~/dev/web")

    #expect(registered)
    #expect(model.repositories == [Repository(fullName: "Acme/Web", localPath: "/Users/dev/web")])
    #expect(model.selectedRepository?.id == "acme/web")
    #expect(model.registrationError == nil)
    #expect(store.saved.repositories == model.repositories)
    #expect(store.saved.selectedRepositoryID == "acme/web")
    let calls = await git.recordedCalls()
    #expect(calls.count == 1)
    #expect(calls.first?.slug.fullName == "acme/web")
    #expect(calls.first?.path == "~/dev/web")
}

@MainActor
@Test func rejectsAFolderThatIsNotAGitRepository() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .notGitRepository),
        github: FakeGitHub()
    )

    let registered = await model.register(input: "acme/web", localPath: "/tmp/notes")

    #expect(!registered)
    #expect(model.registrationError == .notGitRepository)
    #expect(model.repositories.isEmpty)
    #expect(store.saveCount == 0)
    #expect(model.registrationErrorMessage == "The local path is not a Git repository.")
}

@MainActor
@Test func rejectsARemoteThatDoesNotMatch() async {
    let store = InMemoryRepositoryStore()
    let remotes = ["https://github.com/other/project.git"]
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .remoteMismatch(remotes: remotes)),
        github: FakeGitHub()
    )

    let registered = await model.register(input: "acme/web", localPath: "/Users/dev/web")

    #expect(!registered)
    #expect(model.registrationError == .remoteMismatch(expected: "acme/web", found: remotes))
    #expect(model.repositories.isEmpty)
    #expect(model.registrationErrorMessage == "The remote does not match acme/web. Found: https://github.com/other/project.git")
}

@MainActor
@Test func rejectsAMissingGitHubRepository() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .valid(root: "/Users/dev/web")),
        github: FakeGitHub(lookup: .notFound)
    )

    let registered = await model.register(input: "acme/missing", localPath: "/Users/dev/web")

    #expect(!registered)
    #expect(model.registrationError == .githubRepositoryNotFound("acme/missing"))
    #expect(model.repositories.isEmpty)
    #expect(model.registrationErrorMessage == "GitHub repository acme/missing was not found.")
}

@MainActor
@Test func rejectsWhenGitHubCannotBeChecked() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .valid(root: "/Users/dev/web")),
        github: FakeGitHub(lookup: .unavailable)
    )

    let registered = await model.register(input: "acme/web", localPath: "/Users/dev/web")

    #expect(!registered)
    #expect(model.registrationError == .githubUnavailable)
    #expect(model.repositories.isEmpty)
}

@MainActor
@Test func rejectsInvalidRepositoryInput() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .valid(root: "/Users/dev/web")),
        github: FakeGitHub()
    )

    let registered = await model.register(input: "not a repository", localPath: "/Users/dev/web")

    #expect(!registered)
    #expect(model.registrationError == .invalidRepository)
    #expect(model.registrationErrorMessage == "Enter a GitHub repository URL or owner/name.")
    #expect(model.repositories.isEmpty)
}

@MainActor
@Test func rejectsAnEmptyLocalPath() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .valid(root: "/Users/dev/web")),
        github: FakeGitHub()
    )

    let registered = await model.register(input: "acme/web", localPath: "  ")

    #expect(!registered)
    #expect(model.registrationError == .invalidLocalPath)
    #expect(model.repositories.isEmpty)
}

@MainActor
@Test func selectingARepositorySurvivesRelaunch() async {
    let first = Repository(fullName: "acme/web", localPath: "/Users/dev/web")
    let second = Repository(fullName: "acme/api", localPath: "/Users/dev/api")
    let store = InMemoryRepositoryStore(saved: RepositoryRegistry(
        repositories: [first, second],
        selectedRepositoryID: first.id
    ))
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .notGitRepository),
        github: FakeGitHub()
    )

    model.select(second)

    #expect(model.selectedRepository == second)
    #expect(store.saved.selectedRepositoryID == second.id)

    let relaunched = RepositoryModel(
        store: store,
        git: FakeGit(result: .notGitRepository),
        github: FakeGitHub()
    )
    #expect(relaunched.selectedRepository == second)
    #expect(relaunched.repositories == [first, second])
}

@MainActor
@Test func showsOpenItemCountsForEachRepository() async {
    let first = Repository(fullName: "acme/web", localPath: "/Users/dev/web")
    let second = Repository(fullName: "acme/api", localPath: "/Users/dev/api")
    let store = InMemoryRepositoryStore(saved: RepositoryRegistry(repositories: [first, second]))
    let github = FakeGitHub(counts: ["Acme/Web": 3, "acme/api": 5])
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .notGitRepository),
        github: github
    )

    await model.refreshOpenCounts()

    #expect(model.openCount(for: first) == 3)
    #expect(model.openCount(for: second) == 5)
}

@MainActor
@Test func registeringAlsoShowsTheOpenItemCount() async {
    let store = InMemoryRepositoryStore()
    let model = RepositoryModel(
        store: store,
        git: FakeGit(result: .valid(root: "/Users/dev/web")),
        github: FakeGitHub(lookup: .found(fullName: "acme/web"), counts: ["acme/web": 4])
    )

    _ = await model.register(input: "acme/web", localPath: "/Users/dev/web")

    #expect(model.openCount(for: model.repositories[0]) == 4)
}

@MainActor
@Test func registrationErrorMessagesFollowTheDisplayLanguage() async {
    let model = RepositoryModel(
        store: InMemoryRepositoryStore(),
        git: FakeGit(result: .notGitRepository),
        github: FakeGitHub(),
        language: .ja
    )

    _ = await model.register(input: "acme/web", localPath: "/tmp/notes")

    #expect(model.registrationErrorMessage == "ローカルパスはGitリポジトリではありません。")
}
