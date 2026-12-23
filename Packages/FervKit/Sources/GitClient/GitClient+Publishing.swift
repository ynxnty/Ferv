import Domain
import Foundation

extension GitClient: GitPublishing {
    public func changes(inWorktree path: String, against base: String, in repository: Repository) async throws -> BranchChanges {
        let branch = try await output(["branch", "--show-current"], at: path).trimmingCharacters(in: .newlines)
        guard !branch.isEmpty else { throw GitError.failed("HEAD is detached. Check out a branch in the worktree.") }
        let remote = try await remoteName(of: repository)
        let tracking = "refs/remotes/\(remote)/\(base)"
        _ = try await output(["fetch", "--quiet", remote, "+refs/heads/\(base):\(tracking)"], at: path)
        let start = try await output(["merge-base", tracking, "HEAD"], at: path).trimmingCharacters(in: .newlines)

        let log = try await output(["log", "-z", "--format=%H%x1f%an%x1f%at%x1f%B", "\(tracking)..HEAD"], at: path)
        let commits = log.split(separator: "\0").compactMap { record -> WorkItemCommit? in
            let fields = record.split(separator: "\u{1F}", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, let time = TimeInterval(fields[2]) else { return nil }
            return WorkItemCommit(
                sha: fields[0], message: fields[3].trimmingCharacters(in: .newlines), author: fields[1],
                date: Date(timeIntervalSince1970: time)
            )
        }
        return BranchChanges(
            branch: branch,
            commits: commits,
            files: try await files(from: start, at: path),
            uncommittedFiles: try await uncommittedFiles(at: path)
        )
    }

    public func push(worktree path: String, branch: String, in repository: Repository) async throws {
        let remote = try await remoteName(of: repository)
        _ = try await output(["push", "--set-upstream", remote, "refs/heads/\(branch):refs/heads/\(branch)"], at: path)
    }

    private func files(from start: String, at path: String) async throws -> [WorkItemFileDiff] {
        // The user's configuration may change how diffs are printed.
        let diff = { (format: [String]) in
            try await output(["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames"] + format + [start, "HEAD"], at: path)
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
