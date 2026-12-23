import Domain
import Foundation
import GitClient
import Testing

/// A clone of `acme/web` whose GitHub remote is served from a local bare repository.
struct Sandbox {
    let directory: URL
    let repository: Repository
    let client = GitClient()

    init() async throws {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "ferv-worktree-tests-\(UUID().uuidString)")
        let remote = directory.appending(path: "remote.git").path
        let root = directory.appending(path: "web").path
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Git reports paths with symlinks such as /var resolved.
        repository = Repository(fullName: "acme/web", localPath: root.hasPrefix("/var/") ? "/private" + root : root)
        try await Self.git(["init", "-q", "--bare", "-b", "trunk", remote])
        try await Self.git(["init", "-q", "-b", "trunk", root])
        try await run("config", "user.name", "Test")
        try await run("config", "user.email", "test@example.com")
        try await run("config", "commit.gpgsign", "false")
        try await run("config", "url.\(remote).insteadOf", "https://github.com/acme/web.git")
        try await run("remote", "add", "origin", "https://github.com/acme/web.git")
        try write("README.md", "hello")
        try await run("add", ".")
        try await run("commit", "-qm", "First")
        try await run("push", "-q", "origin", "trunk")
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }

    @discardableResult
    static func git(_ arguments: [String]) async throws -> String {
        let result = await ProcessRunner.run("/usr/bin/git", arguments)
        try #require(result.exitCode == 0, "git \(arguments.joined(separator: " ")): \(result.standardError)")
        return result.standardOutput.trimmingCharacters(in: .newlines)
    }

    @discardableResult
    func run(_ arguments: [String], at path: String? = nil) async throws -> String {
        try await Self.git(["-C", path ?? repository.localPath] + arguments)
    }

    @discardableResult
    func run(_ arguments: String..., at path: String? = nil) async throws -> String {
        try await Self.git(["-C", path ?? repository.localPath] + arguments)
    }

    func write(_ file: String, _ text: String, at path: String? = nil) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path ?? repository.localPath).appending(path: file))
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
}

@Test func createsAWorktreeThatDoesNotShowUpInTheRepository() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }

    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)

    #expect(worktree == GitWorktree(path: sandbox.repository.localPath + "/.worktrees/issue-4", branch: "feat/issue-4"))
    #expect(sandbox.exists(worktree.path + "/README.md"))
    #expect(try await sandbox.run("status", "--porcelain") == "")
    #expect(try await sandbox.client.worktrees(in: sandbox.repository) == [worktree])
    #expect(try await sandbox.client.branches(in: sandbox.repository) == ["trunk", "feat/issue-4"])

    // Creating another one does not register the exclusion twice.
    let second = try await sandbox.client.createWorktree(named: "issue-4", branch: "other", in: sandbox.repository)
    #expect(second.path == sandbox.repository.localPath + "/.worktrees/issue-4-2")
    let exclude = try String(contentsOfFile: sandbox.repository.localPath + "/.git/info/exclude", encoding: .utf8)
    #expect(exclude.components(separatedBy: ".worktrees/").count == 2)
}

@Test func newBranchesStartFromTheLatestDefaultBranch() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    // Somebody else pushes to the default branch.
    let other = sandbox.directory.appending(path: "other").path
    try await Sandbox.git(["clone", "-q", sandbox.directory.appending(path: "remote.git").path, other])
    try await sandbox.run(
        "-c", "user.name=O", "-c", "user.email=o@example.com", "commit", "-q", "--allow-empty", "-m", "Second", at: other
    )
    try await sandbox.run("push", "-q", at: other)
    // Local work must not leak into the new branch.
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Local only")

    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)

    #expect(try await sandbox.run("log", "--format=%s", at: worktree.path) == "Second\nFirst")
}

@Test func refusesUnusableBranchNames() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let create = { (branch: String) in
        _ = try await sandbox.client.createWorktree(named: "x", branch: branch, in: sandbox.repository)
    }

    await #expect(throws: GitError.branchExists("trunk")) { try await create("trunk") }
    await #expect(throws: GitError.invalidBranchName("a b")) { try await create("a b") }
    await #expect(throws: GitError.invalidBranchName("-d")) { try await create("-d") }
    #expect(!sandbox.exists(sandbox.repository.localPath + "/.worktrees/x"))
}

@Test func removesACleanWorktreeAndKeepsItsBranch() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)

    #expect(try await sandbox.client.unsavedWork(inWorktree: worktree.path).isEmpty)
    try await sandbox.client.removeWorktree(at: worktree.path, in: sandbox.repository, discardingUnsavedWork: false)

    #expect(!sandbox.exists(worktree.path))
    #expect(try await sandbox.run("branch", "--list", "feat/issue-4").contains("feat/issue-4"))
}

@Test func unsavedWorkIsNeverRemovedWithoutPermission() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    let remove = { (discard: Bool) in
        try await sandbox.client.removeWorktree(at: worktree.path, in: sandbox.repository, discardingUnsavedWork: discard)
    }

    // An unpushed commit alone is enough, although Git itself would allow the removal.
    try sandbox.write("new.txt", "1", at: worktree.path)
    try await sandbox.run("add", ".", at: worktree.path)
    try await sandbox.run("commit", "-qm", "Add file", at: worktree.path)
    let sha = try await sandbox.run("rev-parse", "--short", "HEAD", at: worktree.path)
    await #expect(throws: GitError.unsavedWork(UnsavedWork(unpushedCommits: ["\(sha) Add file"]))) { try await remove(false) }

    try sandbox.write("README.md", "changed", at: worktree.path)
    try sandbox.write("日本 語.txt", "untracked", at: worktree.path)
    let work = try await sandbox.client.unsavedWork(inWorktree: worktree.path)
    #expect(work.uncommittedFiles == ["README.md", "日本 語.txt"])
    await #expect(throws: GitError.unsavedWork(work)) { try await remove(false) }
    #expect(sandbox.exists(worktree.path + "/new.txt"))

    try await remove(true)
    #expect(!sandbox.exists(worktree.path))
    #expect(try await sandbox.run("log", "-1", "--format=%s", "feat/issue-4") == "Add file")
}

@Test func commitsOnNoBranchAreReported() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "On the branch", at: worktree.path)
    #expect(try await !sandbox.client.unsavedWork(inWorktree: worktree.path).hasCommitsOutsideBranches)

    try await sandbox.run("checkout", "-q", "--detach", at: worktree.path)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Lost", at: worktree.path)
    #expect(try await sandbox.client.unsavedWork(inWorktree: worktree.path).hasCommitsOutsideBranches)
}

@Test func existingExclusionsAreKeptInAnyEncoding() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let file = URL(fileURLWithPath: sandbox.repository.localPath + "/.git/info/exclude")
    let shiftJIS = Data([0x23, 0x93, 0xFA, 0x96, 0x7B, 0x0A]) + Data("secret.txt".utf8)
    try shiftJIS.write(to: file)

    _ = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)

    #expect(try Data(contentsOf: file) == shiftJIS + Data("\n.worktrees/\n".utf8))
}

@Test func pushedCommitsCountAsSaved() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    try await sandbox.run("commit", "-q", "--allow-empty", "-m", "Work", at: worktree.path)
    try await sandbox.run("push", "-q", "origin", "feat/issue-4", at: worktree.path)

    #expect(try await sandbox.client.unsavedWork(inWorktree: worktree.path).isEmpty)
}

@Test func worktreesDeletedOutsideFervAreNotListed() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    let worktree = try await sandbox.client.createWorktree(named: "issue-4", branch: "feat/issue-4", in: sandbox.repository)
    try FileManager.default.removeItem(atPath: worktree.path)

    #expect(try await sandbox.client.worktrees(in: sandbox.repository) == [])
    // The folder can be used again.
    let again = try await sandbox.client.createWorktree(named: "issue-4", branch: "second", in: sandbox.repository)
    #expect(again.path == worktree.path)
}
