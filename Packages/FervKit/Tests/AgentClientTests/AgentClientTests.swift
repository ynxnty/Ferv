import AgentClient
import Domain
import Foundation
import Testing

private func makeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ferv-agent-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writeExecutable(_ script: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try script.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

private actor PathRecorder {
    private var paths: [String] = []
    func record(_ path: String) { paths.append(path) }
    func recorded() -> [String] { paths }
}

@Test func locatesExecutableFromPATH() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("bin")
    let executable = bin.appendingPathComponent("devin")
    try writeExecutable("#!/bin/sh\nexit 0\n", to: executable)

    let client = AgentClient(
        environment: ["PATH": bin.path],
        homeDirectory: root.appendingPathComponent("home"),
        appBundleDirectories: [],
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable(preferredPath: "devin") == executable.path)
}

@Test func locatesCLIBundledInsideDevinApp() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bundled = root.appendingPathComponent("Devin.app/Contents/Resources/app/extensions/windsurf/devin/bin/devin")
    try writeExecutable("#!/bin/sh\nexit 0\n", to: bundled)

    let client = AgentClient(
        environment: ["PATH": ""],
        homeDirectory: root.appendingPathComponent("home"),
        appBundleDirectories: [bundled.deletingLastPathComponent()],
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable(preferredPath: "devin") == bundled.path)
}

@Test func locatesExecutableFromHomebrew() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let homebrew = root.appendingPathComponent("homebrew/bin")
    let executable = homebrew.appendingPathComponent("devin")
    try writeExecutable("#!/bin/sh\nexit 0\n", to: executable)

    let client = AgentClient(
        environment: ["PATH": ""],
        homeDirectory: root.appendingPathComponent("home"),
        appBundleDirectories: [],
        homebrewDirectories: [homebrew]
    )

    #expect(await client.locateExecutable(preferredPath: "devin") == executable.path)
}

@Test func locatesExecutableFromLocalBin() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let home = root.appendingPathComponent("home")
    let executable = home.appendingPathComponent(".local/bin/devin")
    try writeExecutable("#!/bin/sh\nexit 0\n", to: executable)

    let client = AgentClient(
        environment: ["PATH": ""],
        homeDirectory: home,
        appBundleDirectories: [],
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable(preferredPath: "devin") == executable.path)
}

@Test func explicitPathIsUsedAsIs() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("custom devin")
    try writeExecutable("#!/bin/sh\nexit 0\n", to: executable)

    let client = AgentClient(
        environment: ["PATH": ""],
        homeDirectory: root,
        appBundleDirectories: [],
        homebrewDirectories: []
    )

    #expect(await client.locateExecutable(preferredPath: executable.path) == executable.path)
    #expect(await client.locateExecutable(preferredPath: root.appendingPathComponent("missing").path) == nil)
}

@Test func authStatusUsesTheFirstLineAndIgnoresTheExitCode() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let signedOut = root.appendingPathComponent("signed-out")
    try writeExecutable("#!/bin/sh\necho 'Not logged in.'\necho 'Run devin auth login to authenticate.'\nexit 0\n", to: signedOut)
    let signedIn = root.appendingPathComponent("signed-in")
    try writeExecutable("#!/bin/sh\necho 'Logged in as developer@example.com'\necho 'extra line'\nexit 0\n", to: signedIn)

    let client = AgentClient(environment: [:], homeDirectory: root, appBundleDirectories: [], homebrewDirectories: [])

    #expect(await client.authStatus(executablePath: signedOut.path) == .signedOut)
    #expect(await client.authStatus(executablePath: signedIn.path) == .signedIn)
}

@Test func signOutRunsLogoutAndReturnsTheCLIsState() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let marker = root.appendingPathComponent("logged-out")
    let executable = root.appendingPathComponent("devin")
    try writeExecutable("""
    #!/bin/sh
    if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
        echo "Logged out."
        touch "\(marker.path)"
        exit 0
    fi
    if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
        echo "Not logged in."
        exit 0
    fi
    exit 1
    """, to: executable)

    let client = AgentClient(environment: [:], homeDirectory: root, appBundleDirectories: [], homebrewDirectories: [])
    let status = await client.signOut(executablePath: executable.path)

    #expect(status == .signedOut)
    #expect(FileManager.default.fileExists(atPath: marker.path))
}

@Test func signInLaunchesTheCLILoginFlow() async throws {
    let recorder = PathRecorder()
    let client = AgentClient(
        environment: [:],
        homeDirectory: URL(fileURLWithPath: "/tmp"),
        appBundleDirectories: [],
        homebrewDirectories: [],
        loginLauncher: { path in
            await recorder.record(path)
            return true
        }
    )

    let launched = await client.signIn(executablePath: "/Applications/Devin.app/devin")

    #expect(launched)
    #expect(await recorder.recorded() == ["/Applications/Devin.app/devin"])
}

@Test func testConnectionRunsModelsList() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let success = root.appendingPathComponent("success")
    try writeExecutable("#!/bin/sh\nif [ \"$1\" = \"models\" ] && [ \"$2\" = \"list\" ]; then echo ok; exit 0; fi; exit 2\n", to: success)
    let failure = root.appendingPathComponent("failure")
    try writeExecutable("#!/bin/sh\necho 'Error: Not logged in. Run devin auth login to authenticate.' >&2\nexit 1\n", to: failure)

    let client = AgentClient(environment: [:], homeDirectory: root, appBundleDirectories: [], homebrewDirectories: [])

    #expect(await client.testConnection(executablePath: success.path) == .success)
    #expect(await client.testConnection(executablePath: failure.path) == .failure("Error: Not logged in. Run devin auth login to authenticate."))
}
