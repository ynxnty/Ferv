import Domain
import Foundation
import GitClient
import Testing

private func makeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ferv-git-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let privatePath = "/private\(url.path)"
    return FileManager.default.fileExists(atPath: privatePath) ? URL(fileURLWithPath: privatePath) : url
}

private func git(_ arguments: [String], in directory: URL) async throws {
    let result = await ProcessRunner.run("/usr/bin/git", ["-C", directory.path] + arguments)
    #expect(result.exitCode == 0, "git \(arguments.joined(separator: " ")) failed: \(result.standardError)")
}

private func makeRepository(remote: String? = nil) async throws -> URL {
    let root = try makeTempDirectory()
    try await git(["init", "-q"], in: root)
    if let remote {
        try await git(["remote", "add", "origin", remote], in: root)
    }
    return root
}

@Test func acceptsHTTPSRemoteMatchingTheRepository() async throws {
    let root = try await makeRepository(remote: "https://github.com/acme/web.git")
    defer { try? FileManager.default.removeItem(at: root) }
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .valid(root: root.path))
}

@Test func acceptsSSHRemoteMatchingTheRepository() async throws {
    let root = try await makeRepository(remote: "git@github.com:Acme/Web.git")
    defer { try? FileManager.default.removeItem(at: root) }
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .valid(root: root.path))
}

@Test func rejectsAFolderThatIsNotAGitRepository() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .notGitRepository)
}

@Test func rejectsARepositoryWithADifferentRemote() async throws {
    let root = try await makeRepository(remote: "https://github.com/other/project.git")
    defer { try? FileManager.default.removeItem(at: root) }
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .remoteMismatch(remotes: ["https://github.com/other/project.git"]))
}

@Test func rejectsARepositoryWithoutRemotes() async throws {
    let root = try await makeRepository()
    defer { try? FileManager.default.removeItem(at: root) }
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .remoteMismatch(remotes: []))
}

@Test func acceptsAMatchingRemoteOtherThanOrigin() async throws {
    let root = try await makeRepository(remote: "https://github.com/other/project.git")
    defer { try? FileManager.default.removeItem(at: root) }
    try await git(["remote", "add", "upstream", "git@github.com:acme/web.git"], in: root)
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: root.path, expected: expected)

    #expect(result == .valid(root: root.path))
}

@Test func findsTheRepositoryRootFromASubfolder() async throws {
    let root = try await makeRepository(remote: "https://github.com/acme/web.git")
    defer { try? FileManager.default.removeItem(at: root) }
    let subfolder = root.appendingPathComponent("Sources")
    try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
    let expected = RepositorySlug(parsing: "acme/web")!

    let result = await GitClient().checkRepository(at: subfolder.path, expected: expected)

    #expect(result == .valid(root: root.path))
}
