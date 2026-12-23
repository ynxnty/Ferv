import Domain
import Foundation
import GitClient
import Testing

@Test func changesListCommitsFilesAndWhatIsNotCommitted() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    let changes = { try await sandbox.client.changes(inWorktree: worktree.path, against: "trunk", in: sandbox.repository) }
    #expect(try await changes() == BranchChanges(branch: "feat/issue-4", commits: [], files: []))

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
    let push = { try await sandbox.client.push(worktree: worktree.path, branch: "feat/issue-4", in: sandbox.repository) }

    try await push()
    // Pushing again without changes must work, so that a failed creation can be retried.
    try await push()
    let remote = sandbox.directory.appending(path: "remote.git").path
    #expect(try await sandbox.run("log", "-1", "--format=%s", "feat/issue-4", at: remote) == "Mine")

    // The same branch diverges: Git's refusal is passed on and the published commit stays.
    try await sandbox.run("commit", "-q", "--amend", "--allow-empty", "-m", "Rewritten", at: worktree.path)
    await #expect(throws: GitError.self) { try await push() }
    #expect(try await sandbox.run("log", "-1", "--format=%s", "feat/issue-4", at: remote) == "Mine")
}
