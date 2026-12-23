import Domain
import Foundation
import GitClient
import Testing

@Test func changesListCommitsFilesAndWhatIsNotCommitted() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    let changes = { try await sandbox.client.changes(inWorktree: worktree.path, against: "trunk", in: sandbox.repository) }
    let base = try await sandbox.run("rev-parse", "HEAD")
    #expect(try await changes() == BranchChanges(branch: "feat/issue-4", head: base, commits: [], files: []))

    // Settings of the user that change the output of `git diff`.
    try await sandbox.run("config", "diff.noprefix", "true")
    try await sandbox.run("config", "color.ui", "always")
    try sandbox.write("README.md", "hello\ndiff --git a/x b/x\n", at: worktree.path)
    try sandbox.write("日本 語.txt", "new\n", at: worktree.path)
    try Data([0, 1, 2, 0]).write(to: URL(fileURLWithPath: worktree.path).appending(path: "image.bin"))
    try await sandbox.run("add", ".", at: worktree.path)
    try await sandbox.run("commit", "-qm", "Change files\n\nWith details", at: worktree.path)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Second", at: worktree.path)
    try sandbox.write("left.txt", "x", at: worktree.path)

    let result = try await changes()
    #expect(result.commits.map(\.message) == ["Second", "Change files\n\nWith details"])
    #expect(result.commits.first?.author == "Test")
    #expect(result.files.map(\.path) == ["README.md", "image.bin", "日本 語.txt"])
    #expect(result.files[0].patch == "@@ -1 +1,2 @@\n-hello\n\\ No newline at end of file\n+hello\n+diff --git a/x b/x")
    #expect(result.files[1].patch == nil)
    #expect(result.files[2].additions == 1)
    #expect(result.uncommittedFiles == ["left.txt"])
}

@Test func changesIgnoreWhatOthersAddedToTheTargetBranch() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Mine", at: worktree.path)
    try sandbox.write("theirs.txt", "x")
    try await sandbox.run("add", ".")
    try await sandbox.run("commit", "-qm", "Theirs")
    try await sandbox.run("push", "-q", "origin", "trunk")

    let result = try await sandbox.client.changes(inWorktree: worktree.path, against: "trunk", in: sandbox.repository)
    #expect(result.commits.map(\.message) == ["Mine"])
    #expect(result.files.isEmpty)
}

@Test func pushingPublishesTheBranchWithoutOverwriting() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Mine", at: worktree.path)
    let push = { try await sandbox.client.push(
        worktree: worktree.path, commit: "HEAD", to: "feat/issue-4", replacingHistory: false, in: sandbox.repository
    ) }

    try await push()
    // Pushing again without changes must work, so that a failed creation can be retried.
    try await push()
    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-1", "--format=%s", "feat/issue-4", at: remote) == "Mine")

    // The same branch diverges: Git's refusal is passed on and the published commit stays.
    try await sandbox.run("commit", "-q", "--amend", "--allow-empty", "-m", "Rewritten", at: worktree.path)
    await #expect(throws: GitError.remoteHasOtherCommits("feat/issue-4")) { try await push() }
    #expect(try await sandbox.run("log", "-1", "--format=%s", "feat/issue-4", at: remote) == "Mine")
}

/// Somebody else's clone.
private func pushFromAnotherClone(_ sandbox: Sandbox, branch: String, message: String) async throws {
    let other = sandbox.directory.appending(path: "other-\(UUID().uuidString)").path
    try await Sandbox.git(["clone", "-q", "-b", branch, sandbox.directory.appending(path: "remote.git").path, other])
    try await sandbox.run(
        "-c", "user.name=O", "-c", "user.email=o@example.com", "commit", "-q", "--allow-empty", "-m", message, at: other
    )
    try await sandbox.run("push", "-q", at: other)
}

/// A worktree for the branch `fix` of a pull request with one commit.
private func makePullRequestWorktree(_ sandbox: Sandbox) async throws -> String {
    try await sandbox.run("branch", "fix")
    try await sandbox.run("push", "-q", "origin", "fix")
    try await sandbox.run("branch", "-D", "fix")
    try await pushFromAnotherClone(sandbox, branch: "fix", message: "Fix")
    return try await sandbox.client.createWorktree(named: "pr-7", checkingOut: "fix", in: sandbox.repository).path
}

@Test func addingCommitsToAPullRequest() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    #expect(try await sandbox.run("log", "-1", "--format=%s", at: path) == "Fix")

    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Address review", at: path)
    let unpushed = try await sandbox.client.unpushedChanges(inWorktree: path, in: sandbox.repository)
    #expect(unpushed.changes.commits.map(\.message) == ["Address review"])
    #expect(unpushed.replacedCommits.isEmpty)

    try await sandbox.client.push(worktree: path, commit: "HEAD", to: "fix", replacingHistory: false, in: sandbox.repository)
    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-2", "--format=%s", "fix", at: remote) == "Address review\nFix")
}

@Test func aRebasedBranchReplacesItsOldCommits() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    try await sandbox.run("commit", "-q", "--amend", "--allow-empty", "-m", "Fix, rebased", at: path)

    let unpushed = try await sandbox.client.unpushedChanges(inWorktree: path, in: sandbox.repository)
    #expect(unpushed.replacedCommits.map(\.message) == ["Fix"])
    await #expect(throws: GitError.remoteHasOtherCommits("fix")) {
        try await sandbox.client.push(worktree: path, commit: "HEAD", to: "fix", replacingHistory: false, in: sandbox.repository)
    }
    try await sandbox.client.push(worktree: path, commit: "HEAD", to: "fix", replacingHistory: true, in: sandbox.repository)

    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-1", "--format=%s", "fix", at: remote) == "Fix, rebased")
}

@Test(arguments: [true, false]) func commitsByOthersAreNeverOverwritten(fetchedBeforePushing: Bool) async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    try await sandbox.run("commit", "-q", "--amend", "--allow-empty", "-m", "Fix, rebased", at: path)
    try await pushFromAnotherClone(sandbox, branch: "fix", message: "By a colleague")
    // Showing the changes fetches the branch, which must not weaken the protection.
    if fetchedBeforePushing {
        let unpushed = try await sandbox.client.unpushedChanges(inWorktree: path, in: sandbox.repository)
        #expect(unpushed.replacedCommits.map(\.message) == ["By a colleague", "Fix"])
    }

    await #expect(throws: GitError.remoteHasOtherCommits("fix")) {
        try await sandbox.client.push(worktree: path, commit: "HEAD", to: "fix", replacingHistory: true, in: sandbox.repository)
    }
    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-1", "--format=%s", "fix", at: remote) == "By a colleague")
}

@Test func aBranchCheckedOutElsewhereIsExplained() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)

    await #expect(throws: GitError.branchCheckedOut(branch: "fix", path: path)) {
        _ = try await sandbox.client.createWorktree(named: "second", checkingOut: "fix", in: sandbox.repository)
    }
    await #expect(throws: GitError.branchCheckedOut(branch: "trunk", path: sandbox.repository.localPath)) {
        _ = try await sandbox.client.createWorktree(named: "second", checkingOut: "trunk", in: sandbox.repository)
    }
}

@Test func anExistingLocalBranchOnlyMovesForward() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    let recreate = {
        try await sandbox.client.removeWorktree(at: path, in: sandbox.repository, discardingUnsavedWork: true)
        _ = try await sandbox.client.createWorktree(named: "pr-7", checkingOut: "fix", in: sandbox.repository)
        return try await sandbox.run("log", "-1", "--format=%s", at: path)
    }

    try await pushFromAnotherClone(sandbox, branch: "fix", message: "Newer")
    #expect(try await recreate() == "Newer")

    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Not pushed yet", at: path)
    #expect(try await recreate() == "Not pushed yet")

    try await pushFromAnotherClone(sandbox, branch: "fix", message: "Conflicting")
    await #expect(throws: GitError.branchDiverged("fix")) { _ = try await recreate() }
    #expect(try await sandbox.run("log", "-1", "--format=%s", "fix") == "Not pushed yet")
}

@Test func aReusedWorktreeCatchesUpWithGitHub() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    try await pushFromAnotherClone(sandbox, branch: "fix", message: "Newer")
    try await sandbox.client.fastForward(worktree: path, in: sandbox.repository)
    #expect(try await sandbox.run("log", "-1", "--format=%s", at: path) == "Newer")

    // Local work stays as it is.
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Local", at: path)
    try await sandbox.client.fastForward(worktree: path, in: sandbox.repository)
    #expect(try await sandbox.run("log", "-1", "--format=%s", at: path) == "Local")
}

@Test(arguments: [false, true]) func onlyTheCommitsThatWereShownArePushed(rebased: Bool) async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let path = try await makePullRequestWorktree(sandbox)
    try await sandbox.run(["commit", "-q", "--allow-empty", "-m", "Shown"] + (rebased ? ["--amend"] : []), at: path)
    let shown = try await sandbox.client.unpushedChanges(inWorktree: path, in: sandbox.repository)

    // The agent goes on while the confirmation is open.
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Later", at: path)
    try await sandbox.client.push(
        worktree: path, commit: shown.changes.head, to: "fix", replacingHistory: rebased, in: sandbox.repository
    )

    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-1", "--format=%s", "fix", at: remote) == "Shown")
    #expect(try await sandbox.client.unpushedChanges(inWorktree: path, in: sandbox.repository).changes.commits.map(\.message) == ["Later"])
}

@Test func aCloneThatFollowsOneBranchCanCheckOutAPullRequest() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    _ = try await makePullRequestWorktree(sandbox)
    let root = sandbox.directory.appending(path: "single").path
    try await Sandbox.git(["clone", "-q", "--single-branch", sandbox.directory.appending(path: "remote.git").path, root])
    try await sandbox.run("remote", "set-url", "origin", "https://github.com/acme/web.git", at: root)
    try await sandbox.run(
        "config", "url.\(sandbox.directory.appending(path: "remote.git").path).insteadOf", "https://github.com/acme/web.git", at: root
    )

    let worktree = try await sandbox.client.createWorktree(
        named: "pr-7", checkingOut: "fix", in: Repository(fullName: "acme/web", localPath: root)
    )
    #expect(try await sandbox.run("log", "-1", "--format=%s", at: worktree.path) == "Fix")
}
