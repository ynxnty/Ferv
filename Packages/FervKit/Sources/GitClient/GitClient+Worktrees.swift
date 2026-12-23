import Domain
import Foundation

extension GitClient: GitWorktrees {
    public func createWorktree(named name: String, branch: String, in repository: Repository) async throws -> GitWorktree {
        let root = repository.localPath
        guard !branch.hasPrefix("-"), await git(["check-ref-format", "--branch", branch], at: root).exitCode == 0 else {
            throw GitError.invalidBranchName(branch)
        }
        guard await git(["show-ref", "--verify", "--quiet", "refs/heads/\(branch)"], at: root).exitCode != 0 else {
            throw GitError.branchExists(branch)
        }
        let base = try await fetchDefaultBranch(of: repository)
        return try await addWorktree(named: name, branch: branch, in: root) { path in
            ["--no-track", "-b", branch, path, base]
        }
    }

    public func createWorktree(named name: String, checkingOut branch: String, in repository: Repository) async throws -> GitWorktree {
        let root = repository.localPath
        let tracking = try await fetch(branch: branch, in: repository)
        guard try await branches(in: repository).contains(branch) else {
            let created = try await addWorktree(named: name, branch: branch, in: root) { path in
                ["--no-track", "-b", branch, path, tracking]
            }
            // Fails in clones that only follow one branch, where Git has no place to record it. Ferv does not need it.
            _ = await git(["branch", "--set-upstream-to=\(tracking.replacingOccurrences(of: "refs/remotes/", with: ""))", branch], at: root)
            return created
        }
        // The local branch may contain work that was never pushed, so it is only moved forward.
        if let user = try await checkouts(at: root).first(where: { $0.branch == branch }) {
            throw GitError.branchCheckedOut(branch: branch, path: user.path)
        }
        if await isAncestor("refs/heads/\(branch)", of: tracking, at: root) {
            _ = try await output(["branch", "--force", branch, tracking], at: root)
        } else if await !isAncestor(tracking, of: "refs/heads/\(branch)", at: root) {
            throw GitError.branchDiverged(branch)
        }
        return try await addWorktree(named: name, branch: branch, in: root) { path in [path, branch] }
    }

    public func fastForward(worktree path: String, in repository: Repository) async throws {
        let branch = try await output(["branch", "--show-current"], at: path).trimmingCharacters(in: .newlines)
        guard !branch.isEmpty else { return }
        let tracking = try await fetch(branch: branch, in: repository)
        guard await isAncestor("HEAD", of: tracking, at: path) else { return }
        _ = try await output(["merge", "--ff-only", "--quiet", tracking], at: path)
    }

    private func addWorktree(
        named name: String, branch: String, in root: String, arguments: (_ path: String) -> [String]
    ) async throws -> GitWorktree {
        try await excludeWorktreeFolder(at: root)
        // Forget worktrees whose folder was deleted, so that their paths can be used again.
        _ = try await output(["worktree", "prune"], at: root)
        let path = Self.freePath(for: name, in: root)
        _ = try await output(["worktree", "add"] + arguments(path), at: root)
        return GitWorktree(path: path, branch: branch)
    }

    private func isAncestor(_ ancestor: String, of descendant: String, at path: String) async -> Bool {
        await git(["merge-base", "--is-ancestor", ancestor, descendant], at: path).exitCode == 0
    }

    public func worktrees(in repository: Repository) async throws -> [GitWorktree] {
        // The first one is the main worktree.
        Array(try await checkouts(at: repository.localPath).dropFirst())
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The main worktree, followed by the linked ones.
    private func checkouts(at root: String) async throws -> [GitWorktree] {
        let list = try await output(["worktree", "list", "--porcelain", "-z"], at: root)
        // Each worktree is a group of fields that ends with an empty field.
        return list.components(separatedBy: "\0\0").compactMap { record -> GitWorktree? in
            let fields = record.split(separator: "\0")
            guard let path = fields.first(where: { $0.hasPrefix("worktree ") })?.dropFirst("worktree ".count) else { return nil }
            let branch = fields.first { $0.hasPrefix("branch refs/heads/") }?.dropFirst("branch refs/heads/".count)
            return GitWorktree(path: String(path), branch: branch.map(String.init))
        }
    }

    public func branches(in repository: Repository) async throws -> Set<String> {
        let names = try await output(["for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads"], at: repository.localPath)
        return Set(names.split(separator: "\n").map(String.init))
    }

    public func unsavedWork(inWorktree path: String) async throws -> UnsavedWork {
        let files = try await uncommittedFiles(at: path)
        let commits = try await output(["log", "--format=%h %s", "HEAD", "--not", "--remotes"], at: path)
        let orphans = try await output(["rev-list", "--max-count=1", "HEAD", "--not", "--branches", "--remotes"], at: path)
        return UnsavedWork(
            uncommittedFiles: files,
            unpushedCommits: commits.split(separator: "\n").map(String.init),
            hasCommitsOutsideBranches: !orphans.isEmpty
        )
    }

    func uncommittedFiles(at path: String) async throws -> [String] {
        try await output(["status", "--porcelain", "-z", "--untracked-files=all", "--no-renames"], at: path)
            .split(separator: "\0").map { String($0.dropFirst(3)) }
    }

    public func removeWorktree(at path: String, in repository: Repository, discardingUnsavedWork: Bool) async throws {
        if !discardingUnsavedWork {
            let work = try await unsavedWork(inWorktree: path)
            guard work.isEmpty else { throw GitError.unsavedWork(work) }
        }
        // Without --force, Git checks again that nothing changed in the meantime.
        let force = discardingUnsavedWork ? ["--force"] : []
        _ = try await output(["worktree", "remove"] + force + [path], at: repository.localPath)
    }

    // MARK: - Remote

    /// Fetches the default branch and returns the commit it points to.
    private func fetchDefaultBranch(of repository: Repository) async throws -> String {
        let root = repository.localPath
        let remote = try await remoteName(of: repository)
        let head = try await output(["ls-remote", "--symref", remote, "HEAD"], at: root)
        guard let ref = head.split(separator: "\n").first(where: { $0.hasPrefix("ref: ") })?
            .dropFirst("ref: ".count).split(separator: "\t").first
        else { throw GitError.failed("The remote has no default branch.") }
        return try await fetch(branch: String(ref.dropFirst("refs/heads/".count)), in: repository)
    }

    /// Fetches one branch and returns the name of its remote-tracking branch.
    func fetch(branch: String, in repository: Repository) async throws -> String {
        let remote = try await remoteName(of: repository)
        let tracking = "refs/remotes/\(remote)/\(branch)"
        _ = try await output(["fetch", "--quiet", remote, "+refs/heads/\(branch):\(tracking)"], at: repository.localPath)
        return tracking
    }

    /// Finds the remote that points to the repository on GitHub.
    func remoteName(of repository: Repository) async throws -> String {
        guard let slug = RepositorySlug(parsing: repository.fullName) else { throw GitError.remoteNotFound }
        let names = try await output(["remote"], at: repository.localPath).split(separator: "\n").map(String.init)
        // `origin` first, in case several remotes point to the same repository.
        for name in names.sorted(by: { a, b in a == "origin" && b != "origin" }) {
            // The configured URL and the one after `insteadOf` rewriting may differ. Either can match.
            let configured = await git(["config", "--get-all", "remote.\(name).url"], at: repository.localPath).standardOutput
            let effective = await git(["remote", "get-url", "--all", name], at: repository.localPath).standardOutput
            if (configured + "\n" + effective).split(separator: "\n").contains(where: {
                RepositorySlug(parsing: String($0))?.matches(slug) == true
            }) { return name }
        }
        throw GitError.remoteNotFound
    }

    // MARK: - Folder

    private static func freePath(for name: String, in root: String) -> String {
        let base = "\(root)/.worktrees/\(name)"
        var path = base
        var suffix = 2
        while FileManager.default.fileExists(atPath: path) {
            path = "\(base)-\(suffix)"
            suffix += 1
        }
        return path
    }

    /// Hides `.worktrees/` from `git status` without touching the repository's own `.gitignore`.
    private func excludeWorktreeFolder(at root: String) async throws {
        let relative = try await output(["rev-parse", "--git-path", "info/exclude"], at: root)
        let file = URL(fileURLWithPath: relative.trimmingCharacters(in: .newlines), relativeTo: URL(fileURLWithPath: root, isDirectory: true))
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Handled as bytes: the user's own entries may use any encoding.
            var content = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : Data()
            let entry = Data(".worktrees/".utf8)
            let newline = UInt8(ascii: "\n")
            guard !content.split(separator: newline).contains(where: { $0 == entry }) else { return }
            if let last = content.last, last != newline { content.append(newline) }
            content.append(entry + [newline])
            try content.write(to: file, options: .atomic)
        } catch {
            throw GitError.failed(error.localizedDescription)
        }
    }

    // MARK: - Running git

    func git(_ arguments: [String], at path: String) async -> ProcessResult {
        // Never wait for a password that nobody can type.
        await ProcessRunner.run(gitExecutable, ["-C", path] + arguments, environment: ["GIT_TERMINAL_PROMPT": "0"])
    }

    /// Runs git and returns its output, or throws its error message.
    func output(_ arguments: [String], at path: String) async throws -> String {
        let result = await git(arguments, at: path)
        guard result.exitCode == 0 else {
            let message = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitError.failed(message.isEmpty ? "git \(arguments.first ?? "") failed." : message)
        }
        return result.standardOutput
    }
}
