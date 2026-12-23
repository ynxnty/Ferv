import Domain
import Foundation

extension GitClient: GitPublishing {
    public func changes(inWorktree path: String, against base: String, in repository: Repository) async throws -> BranchChanges {
        let branch = try await currentBranch(at: path)
        let tracking = try await fetch(branch: base, in: repository)
        // The agent may commit at any time, so everything refers to one fixed commit.
        let head = try await headCommit(at: path)
        let start = try await output(["merge-base", tracking, head], at: path).trimmingCharacters(in: .newlines)
        return BranchChanges(
            branch: branch,
            head: head,
            commits: try await commits("\(tracking)..\(head)", at: path),
            files: try await files(from: start, to: head, at: path),
            uncommittedFiles: try await uncommittedFiles(at: path)
        )
    }

    public func unpushedChanges(inWorktree path: String, in repository: Repository) async throws -> UnpushedChanges {
        let branch = try await currentBranch(at: path)
        let tracking = try await fetch(branch: branch, in: repository)
        let head = try await headCommit(at: path)
        return UnpushedChanges(
            changes: BranchChanges(
                branch: branch,
                head: head,
                commits: try await commits("\(tracking)..\(head)", at: path),
                files: try await files(from: tracking, to: head, at: path),
                uncommittedFiles: try await uncommittedFiles(at: path)
            ),
            replacedCommits: try await commits("\(head)..\(tracking)", at: path)
        )
    }

    public func push(
        worktree path: String, commit: String, to branch: String, replacingHistory: Bool, in repository: Repository
    ) async throws {
        let remote = try await remoteName(of: repository)
        // The lease alone compares with the last fetch, and Ferv fetches to show the changes.
        // `--force-if-includes` also requires that this worktree once contained what is about to be replaced.
        let force = replacingHistory ? ["--force-with-lease=\(branch)", "--force-if-includes"] : []
        let result = await git(
            ["push", "--porcelain"] + force + [remote, "\(commit):refs/heads/\(branch)"], at: path
        )
        guard result.exitCode != 0 else {
            // Only a convenience for whoever uses the worktree next.
            _ = await git(["branch", "--set-upstream-to=\(remote)/\(branch)", branch], at: path)
            return
        }
        // With --porcelain, a refused branch is a line that starts with "!".
        let refused = result.standardOutput.split(separator: "\n").contains { $0.hasPrefix("!") && $0.contains("[rejected]") }
        if refused { throw GitError.remoteHasOtherCommits(branch) }
        let message = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        throw GitError.failed(message.isEmpty ? "git push failed." : message)
    }

    private func currentBranch(at path: String) async throws -> String {
        let branch = try await output(["branch", "--show-current"], at: path).trimmingCharacters(in: .newlines)
        guard !branch.isEmpty else { throw GitError.failed("HEAD is detached. Check out a branch in the worktree.") }
        return branch
    }

    private func headCommit(at path: String) async throws -> String {
        try await output(["rev-parse", "HEAD"], at: path).trimmingCharacters(in: .newlines)
    }

    private func commits(_ range: String, at path: String) async throws -> [WorkItemCommit] {
        let log = try await output(["log", "-z", "--format=%H%x1f%an%x1f%at%x1f%B", range], at: path)
        return log.split(separator: "\0").compactMap { record in
            let fields = record.split(separator: "\u{1F}", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, let time = TimeInterval(fields[2]) else { return nil }
            return WorkItemCommit(
                sha: fields[0], message: fields[3].trimmingCharacters(in: .newlines), author: fields[1],
                date: Date(timeIntervalSince1970: time)
            )
        }
    }

    private func files(from start: String, to end: String, at path: String) async throws -> [WorkItemFileDiff] {
        // The user's configuration may change how diffs are printed.
        let diff = { (format: [String]) in
            try await output(["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames"] + format + [start, end], at: path)
        }
        let counts = try await diff(["--numstat", "-z"]).split(separator: "\0")
        // Lines inside a file's diff always start with a space, a sign, or a backslash.
        var patches: [[Substring]] = []
        for line in try await diff(["--patch"]).split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("diff --git ") { patches.append([]) }
            if !patches.isEmpty { patches[patches.count - 1].append(line) }
        }
        return counts.enumerated().compactMap { index, count in
            let fields = count.split(separator: "\t", maxSplits: 2).map(String.init)
            guard fields.count == 3 else { return nil }
            let hunks = index < patches.count ? patches[index].drop { !$0.hasPrefix("@@") } : []
            return WorkItemFileDiff(
                path: fields[2], additions: Int(fields[0]) ?? 0, deletions: Int(fields[1]) ?? 0,
                patch: hunks.isEmpty ? nil : hunks.joined(separator: "\n")
            )
        }
    }
}
