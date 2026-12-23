import Foundation

/// The captured result of running a command line tool.
public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let standardOutput: String
    public let standardError: String
    public let launchFailed: Bool

    public init(exitCode: Int32, standardOutput: String, standardError: String, launchFailed: Bool) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.launchFailed = launchFailed
    }
}

/// Runs executables without a shell, capturing their output concurrently.
public enum ProcessRunner {
    /// - Parameters:
    ///   - environment: Variables to set in addition to the app's own.
    ///   - timeout: Ends the process after this time, for tools that might wait forever.
    public static func run(
        _ executablePath: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        directory: String? = nil,
        timeout: Duration? = nil
    ) async -> ProcessResult {
        let process = Process()
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        // `waitUntilExit()` can miss the exit of a short process when called from a concurrency thread
        // and then never returns, so the exit is observed through a handler set before launching.
        let (exits, exit) = AsyncStream.makeStream(of: Int32.self)
        process.terminationHandler = { finished in
            exit.yield(finished.terminationStatus)
            exit.finish()
        }

        do {
            try process.run()
            let watchdog = timeout.map { timeout in
                Task {
                    try await Task.sleep(for: timeout)
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            defer { watchdog?.cancel() }
            async let outputData = readToEnd(outputPipe.fileHandleForReading)
            async let errorData = readToEnd(errorPipe.fileHandleForReading)
            let (output, error) = await (outputData, errorData)
            let exitCode = await exits.first { _ in true } ?? -1
            return ProcessResult(
                exitCode: exitCode,
                standardOutput: String(decoding: output, as: UTF8.self),
                standardError: String(decoding: error, as: UTF8.self),
                launchFailed: false
            )
        } catch {
            return ProcessResult(
                exitCode: -1,
                standardOutput: "",
                standardError: error.localizedDescription,
                launchFailed: true
            )
        }
    }

    private static func readToEnd(_ handle: FileHandle) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: handle.readDataToEndOfFile())
            }
        }
    }
}

/// Finds executables in PATH and in common install locations, even when Finder starts the app.
public enum ExecutableLocator {
    public static func searchDirectories(
        environment: [String: String],
        homeDirectory: URL,
        extraDirectories: [URL]
    ) -> [String] {
        var directories: [String] = []
        if let path = environment["PATH"] {
            directories += path.split(separator: ":").map(String.init).filter { !$0.isEmpty }
        }
        directories += extraDirectories.map(\.path)
        directories.append(homeDirectory.appendingPathComponent(".local/bin").path)
        return directories
    }

    public static func locate(
        _ name: String,
        environment: [String: String],
        homeDirectory: URL,
        extraDirectories: [URL]
    ) -> String? {
        for directory in searchDirectories(
            environment: environment,
            homeDirectory: homeDirectory,
            extraDirectories: extraDirectories
        ) {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name).path
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }

    public static func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }
}
