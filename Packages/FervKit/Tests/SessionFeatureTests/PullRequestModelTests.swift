import Domain
import Foundation
import SessionFeature
import Testing

private actor FakePublishing: GitPublishing, GitHubPullRequests {
    var changes: BranchChanges
    var existing: Int?
    var pushFailure: GitError?
    var createFailure: GitHubAPIError?
    /// Creates the pull request, but reports a failure.
    var losesAnswer = false
    var replaced: [WorkItemCommit] = []
    private(set) var log: [String] = []

    func set(branch: String) {
        changes = BranchChanges(branch: branch, head: "abc", commits: changes.commits, files: [])
    }

    func set(replaced: [WorkItemCommit]) { self.replaced = replaced }

    init(commits: Int = 1, uncommitted: [String] = []) {
        changes = BranchChanges(
            branch: "feat/issue-4", head: "abc",
            commits: (0..<commits).map {
                WorkItemCommit(sha: "\($0)", message: "Commit \($0)", author: "a", date: Date(timeIntervalSince1970: 0))
            },
            files: [], uncommittedFiles: uncommitted
        )
    }

    func set(push: GitError? = nil, create: GitHubAPIError? = nil, losesAnswer: Bool = false) {
        pushFailure = push
        createFailure = create
        self.losesAnswer = losesAnswer
    }

    func changes(inWorktree path: String, against base: String, in repository: Repository) async throws -> BranchChanges {
        log.append("compare \(base)")
        return changes
    }

    func unpushedChanges(inWorktree path: String, in repository: Repository) async throws -> UnpushedChanges {
        UnpushedChanges(changes: changes, replacedCommits: replaced)
    }

    func push(worktree path: String, commit: String, to branch: String, replacingHistory: Bool, in repository: Repository) async throws {
        if let pushFailure { throw pushFailure }
        log.append("push \(commit) \(branch)" + (replacingHistory ? " replacing" : ""))
    }

    func branches(in repository: String) async throws -> RepositoryBranches {
        RepositoryBranches(defaultBranch: "main", names: ["main", "release"])
    }

    func openPullRequest(from branch: String, in repository: String) async throws -> Int? { existing }

    func createPullRequest(_ pullRequest: NewPullRequest, in repository: String) async throws -> Int {
        if let createFailure { throw createFailure }
        log.append("create \(pullRequest.title) | \(pullRequest.body) | \(pullRequest.source) > \(pullRequest.target)")
        if losesAnswer {
            existing = 30
            throw GitHubAPIError.offline
        }
        return 30
    }
}

@MainActor
private func makeModel(_ fake: FakePublishing) -> PullRequestModel {
    let worktree = SavedWorktree(itemID: item, path: "/tmp/w", branch: "feat/issue-4", createdAt: Date())
    let record = SessionRecord(itemID: item, kind: .issue, profile: .devinCLI, worktree: worktree, startedAt: Date())
    return PullRequestModel(record: record, issueTitle: "Crash", repository: web, language: .en, git: fake, github: fake)
}

@MainActor
@Test func nothingIsPushedBeforeSubmitting() async {
    let fake = FakePublishing()
    let model = makeModel(fake)
    await model.load()
    await model.setTarget("release")

    #expect(await fake.log == ["compare main", "compare release"])
    #expect(!model.linksTheIssue)
    #expect(model.canSubmit)

    let id = await model.submit()
    #expect(id == WorkItemID(repository: "acme/web", number: 30))
    #expect(await fake.log.suffix(2) == ["push abc feat/issue-4", "create Crash | Closes #4 | feat/issue-4 > release"])
}

@MainActor
@Test func aPullRequestNeedsCommitsAndATitle() async {
    let empty = makeModel(FakePublishing(commits: 0, uncommitted: ["a.txt"]))
    await empty.load()
    #expect(!empty.canSubmit)
    #expect(empty.changes?.uncommittedFiles == ["a.txt"])
    #expect(await empty.submit() == nil)

    let untitled = makeModel(FakePublishing())
    await untitled.load()
    untitled.title = "  "
    #expect(!untitled.canSubmit)
}

@MainActor
@Test func submittingCanBeRepeatedAfterAFailure() async {
    let fake = FakePublishing()
    let model = makeModel(fake)
    await model.load()
    model.title = "Edited title"

    await fake.set(push: .failed("rejected"))
    #expect(await model.submit() == nil)
    #expect(model.failure == "rejected")

    await fake.set(create: .server("Validation Failed"))
    #expect(await model.submit() == nil)
    #expect(model.failure == "Validation Failed")
    #expect(model.title == "Edited title")

    await fake.set()
    #expect(await model.submit()?.number == 30)
    #expect(model.failure == nil)
}

@MainActor
@Test func aLostAnswerDoesNotCreateASecondPullRequest() async {
    let fake = FakePublishing()
    let model = makeModel(fake)
    await model.load()
    await fake.set(losesAnswer: true)

    #expect(await model.submit() == nil)
    #expect(await model.submit()?.number == 30)
    #expect(await fake.log.filter { $0.hasPrefix("create") }.count == 1)
}

@MainActor
@Test func pushingARewrittenBranchReplacesItsHistory() async {
    let fake = FakePublishing()
    let worktree = SavedWorktree(itemID: item, path: "/tmp/w", branch: "feat/issue-4", createdAt: Date())
    let record = SessionRecord(itemID: item, kind: .pullRequest, profile: .devinCLI, worktree: worktree, startedAt: Date())
    let model = PushModel(record: record, branch: "feat/issue-4", repository: web, language: .en, git: fake)
    #expect(await !model.submit())

    await model.load()
    #expect(!model.replacesHistory)
    #expect(await model.submit())

    await fake.set(replaced: [WorkItemCommit(sha: "old", message: "Old", author: "a", date: Date())])
    await model.load()
    #expect(model.replacesHistory)
    #expect(await model.submit())
    #expect(await fake.log == ["push abc feat/issue-4", "push abc feat/issue-4 replacing"])

    await fake.set(push: .remoteHasOtherCommits("feat/issue-4"))
    #expect(await !model.submit())
    #expect(model.failure?.contains("Nothing was pushed") == true)
}

@MainActor
@Test func branchesOthersWorkOnAreNeverPushedTo() async {
    let fake = FakePublishing()
    await fake.set(branch: "main")
    let model = makeModel(fake)
    await model.load()
    #expect(model.isOnSharedBranch && !model.canSubmit)
    // Choosing another target does not make it acceptable to push to the default branch.
    await model.setTarget("release")
    #expect(model.isOnSharedBranch && !model.canSubmit)
    await fake.set(branch: "release")
    await model.load()
    #expect(model.isOnSharedBranch)
    #expect(await model.submit() == nil)
    #expect(await !fake.log.contains { $0.hasPrefix("push") })
}

@MainActor
@Test func commitsOnAnotherBranchAreNotPushedToThePullRequest() async {
    let fake = FakePublishing()
    await fake.set(branch: "experiment")
    let record = SessionRecord(
        itemID: item, kind: .pullRequest, profile: .devinCLI,
        worktree: SavedWorktree(itemID: item, path: "/tmp/w", branch: "fix", createdAt: Date()), startedAt: Date()
    )
    let model = PushModel(record: record, branch: "fix", repository: web, language: .en, git: fake)
    await model.load()
    #expect(!model.canSubmit)
    #expect(model.failure?.contains("The worktree is on experiment") == true)
}
