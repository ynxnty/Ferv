import Domain
import Foundation

/// Implements Domain's Git protocol by running the system `git`.
public struct GitClient: Git {
    private let gitExecutable: String

    public init(gitExecutable: String = "/usr/bin/git") {
        self.gitExecutable = gitExecutable
    }

    public func checkRepository(at path: String, expected: RepositorySlug) async -> GitRepositoryCheck {
        let expanded = NSString(string: path.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.resolvingSymlinksInPath().path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return .notGitRepository }

        let topLevel = await ProcessRunner.run(gitExecutable, ["-C", standardized, "rev-parse", "--show-toplevel"])
        guard topLevel.exitCode == 0 else { return .notGitRepository }
        let root = topLevel.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !root.isEmpty else { return .notGitRepository }

        let remotesOutput = await ProcessRunner.run(gitExecutable, ["-C", root, "remote", "-v"])
        guard remotesOutput.exitCode == 0 else { return .remoteMismatch(remotes: []) }
        let remotes = Self.remoteURLs(from: remotesOutput.standardOutput)
        if remotes.contains(where: { RepositorySlug(parsing: $0)?.matches(expected) == true }) {
            return .valid(root: root)
        }
        return .remoteMismatch(remotes: remotes)
    }

    private static func remoteURLs(from output: String) -> [String] {
        var seen: Set<String> = []
        var urls: [String] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2 else { continue }
            let url = String(fields[1])
            if seen.insert(url).inserted { urls.append(url) }
        }
        return urls
    }
}
