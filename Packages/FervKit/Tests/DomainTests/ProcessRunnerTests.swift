import Domain
import Foundation
import Testing

/// Short-lived processes can exit before the runner starts waiting for them.
@Test(.timeLimit(.minutes(1))) func manyShortProcessesAllFinish() async {
    let finished = await withTaskGroup(of: Bool.self) { group in
        for index in 0..<400 {
            group.addTask {
                let result = await ProcessRunner.run("/bin/sh", ["-c", "echo \(index); exit 3"])
                return result.exitCode == 3 && result.standardOutput == "\(index)\n"
            }
        }
        return await group.reduce(into: 0) { count, ok in count += ok ? 1 : 0 }
    }
    #expect(finished == 400)
}

@Test func reportsWhenTheExecutableCannotBeLaunched() async {
    let result = await ProcessRunner.run("/nonexistent/tool", [])
    #expect(result.launchFailed)
}

@Test(.timeLimit(.minutes(1))) func aProcessThatNeverEndsIsStopped() async {
    let result = await ProcessRunner.run("/bin/sleep", ["300"], timeout: .milliseconds(200))
    #expect(result.exitCode == SIGKILL)
}
