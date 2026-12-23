import Domain
import Foundation
import SessionFeature
import Testing

private func conversation(_ id: String, at time: Double) -> AgentConversation {
    AgentConversation(id: id, lastActivityAt: Date(timeIntervalSince1970: time))
}

/// Resuming needs a worktree that exists on disk.
@MainActor
private func makeFixture() throws -> (RunFixture, Repository, URL) {
    let root = FileManager.default.temporaryDirectory.appending(path: "ferv-resume-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
        at: root.appending(path: ".worktrees/issue-4"), withIntermediateDirectories: true
    )
    return (RunFixture(), Repository(fullName: "acme/web", localPath: root.path), root)
}

@MainActor
@Test func aStoppedSessionContinuesTheSameConversationAfterARestart() async throws {
    let (fixture, repository, root) = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }
    fixture.agent.stored = [conversation("older", at: 10)]
    await fixture.model.openDraft(for: makeIssue(), in: repository)
    await fixture.model.run(item, in: repository)
    fixture.agent.stored = [conversation("older", at: 99), conversation("mine", at: 50)]
    fixture.agent.processes[0].print("<working>")
    await eventually { fixture.model.records[item]?.conversationID == "mine" }

    // Ferv is killed: nothing is told that the Session has ended.
    let model = fixture.restarted()
    #expect(model.status(of: item) == .stopped)
    #expect(model.liveSessions.isEmpty)

    await model.resume(item)
    #expect(fixture.agent.launches.last?.start == .resume(conversationID: "mine"))
    #expect(fixture.agent.launches.last?.directory == root.path + "/.worktrees/issue-4")
    #expect(model.sessions[item]?.isLive == true)
    await model.resume(item)
    #expect(fixture.agent.launches.count == 2)
}

@MainActor
@Test func aConversationTheCLINoLongerHasIsNotReplacedByANewOne() async throws {
    let (fixture, repository, root) = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }
    await fixture.model.openDraft(for: makeIssue(), in: repository)
    await fixture.model.run(item, in: repository)
    fixture.agent.stored = [conversation("mine", at: 50)]
    fixture.agent.processes[0].print("<working>")
    await eventually { fixture.model.records[item]?.conversationID == "mine" }

    let model = fixture.restarted()
    fixture.agent.stored = [conversation("another", at: 60)]
    await model.resume(item)
    #expect(model.launchFailures[item] == "The CLI no longer has this conversation. Assign again to start a new one.")

    fixture.agent.stored = nil
    await model.resume(item)
    #expect(model.launchFailures[item] == "The CLI's conversations could not be read.")

    try FileManager.default.removeItem(at: root)
    await model.resume(item)
    #expect(model.launchFailures[item] == "The worktree of this session no longer exists.")
    #expect(fixture.agent.launches.count == 1)
    #expect(model.status(of: item) == .stopped)
}

@MainActor
@Test func quittingAsksOnlyWhenWorkCouldBeInterrupted() async throws {
    let fixture = RunFixture()
    #expect(!fixture.model.hasUnfinishedWork)
    let (first, firstProcess) = try await fixture.run()
    #expect(fixture.model.hasUnfinishedWork)
    for (output, status, asks) in [
        ("<done>", SessionStatus.completed, false), ("<approval>", .waitingForApproval, true), ("<idle>", .ready, false),
        ("<question>", .waitingForAnswer, true), ("<working>", .running, true),
    ] {
        firstProcess.print(output)
        await eventually { first.status == status }
        #expect(fixture.model.hasUnfinishedWork == asks, "\(status)")
    }

    let (_, secondProcess) = try await fixture.run(makeIssue(number: 5))
    await fixture.model.endAll()
    #expect(firstProcess.terminated && secondProcess.terminated)
    #expect(fixture.model.liveSessions.isEmpty)
    #expect(!fixture.model.hasUnfinishedWork)

    await fixture.model.openDraft(for: makeIssue(number: 6), in: web)
    await fixture.model.run(WorkItemID(repository: "acme/web", number: 6), in: web)
    #expect(fixture.agent.launches.count == 2)
}

@MainActor
@Test func removingTheWorktreeForgetsTheStoppedSession() async throws {
    let fixture = RunFixture()
    let (session, process) = try await fixture.run()
    fixture.model.dropMissingWorktrees(in: web)
    #expect(fixture.model.records[item] != nil)

    process.exit(.code(0))
    await eventually { !session.isLive }
    await fixture.worktrees.requestRemoval(of: session.worktree, in: web)
    fixture.model.dropMissingWorktrees(in: web)

    #expect(fixture.model.status(of: item) == nil)
    #expect(fixture.records.records.isEmpty)
}

@MainActor
@Test func theConversationIsFoundWithoutStateSignals() async throws {
    let fixture = RunFixture()
    let (session, _) = try await fixture.run()
    fixture.agent.stored = [conversation("mine", at: 50)]
    await eventually { fixture.records.records.first?.conversationID == "mine" }
    #expect(session.status == .unknown)
}

@MainActor
@Test func quittingRemembersTheConversationThatIsOnScreen() async throws {
    let fixture = RunFixture()
    _ = try await fixture.run()
    fixture.agent.stored = [conversation("first", at: 50)]
    await eventually { fixture.records.records.first?.conversationID == "first" }

    // The user starts another conversation in the terminal and quits right away.
    fixture.agent.stored = [conversation("first", at: 50), conversation("second", at: 60)]
    await fixture.model.endAll()

    #expect(fixture.records.records.first?.conversationID == "second")
}

@MainActor
@Test func aSessionResumedOnAClosedItemKeepsRunning() async throws {
    let (fixture, repository, root) = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }
    await fixture.model.openDraft(for: makeIssue(), in: repository)
    await fixture.model.run(item, in: repository)
    let first = try #require(fixture.model.sessions[item])
    // The CLI stores the conversation only now, so it has to be looked up before the Session ends.
    fixture.agent.stored = [conversation("mine", at: 50)]
    fixture.agent.processes[0].print("<done>")
    await eventually { first.status == .completed }
    fixture.model.updateItemStates([item: .closed])
    await eventually { !first.isLive }
    #expect(fixture.model.records[item]?.conversationID == "mine")

    await fixture.model.resume(item, itemState: .closed)
    let resumed = try #require(fixture.model.sessions[item])
    #expect(resumed.id != first.id)
    fixture.agent.processes[1].print("<done>")
    await eventually { resumed.status == .completed }
    fixture.model.updateItemStates([item: .closed])
    try await Task.sleep(for: .milliseconds(20))
    #expect(resumed.isLive && !resumed.endsWhenIdle)

    // The user is told that this one is theirs to end. That ends with the Session, or when the item is reopened.
    #expect(!first.continuesOnClosedItem)
    #expect(resumed.continuesOnClosedItem)
    fixture.model.updateItemStates([item: .open])
    #expect(!resumed.continuesOnClosedItem)
    fixture.model.updateItemStates([item: .closed])
    #expect(!resumed.continuesOnClosedItem && resumed.endsWhenIdle)
}
