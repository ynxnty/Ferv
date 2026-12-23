import Domain
import Foundation
import Observation

/// A Session whose CLI was launched by this run of Ferv.
@MainActor
@Observable
public final class LiveSession: Identifiable {
    public let id: UUID
    public let itemID: WorkItemID
    public let kind: WorkItemKind
    public let profile: CLIProfile
    public let worktree: SavedWorktree
    public let startedAt: Date

    public private(set) var status = SessionStatus.unknown
    public private(set) var exit: TerminalExit?
    /// Whether an approval request is open and the user has not touched the terminal since it appeared.
    public private(set) var canApprove = false
    /// Whether an approval request is open that has not been answered with a button.
    public private(set) var canDeny = false
    public private(set) var isEnding = false
    /// The state of the issue or pull request on GitHub, as far as Ferv knows.
    public private(set) var itemState: WorkItemState
    /// Whether the item was closed while this Session was running, so that it ends once the agent has nothing left to do.
    public private(set) var endsWhenIdle = false
    /// Whether the Session ended because its item was closed.
    public private(set) var endedWithItem = false

    let screen = TerminalScreen()
    private let process: any TerminalProcess
    private let agent: any AgentRunner
    private var signals: any AgentSignalReader
    @ObservationIgnored private var statusObservers: [(SessionStatus) -> Void] = []

    init(record: SessionRecord, itemState: WorkItemState, process: any TerminalProcess, agent: any AgentRunner) {
        id = UUID()
        itemID = record.itemID
        kind = record.kind
        profile = record.profile
        worktree = record.worktree
        startedAt = record.startedAt
        self.itemState = itemState
        self.process = process
        self.agent = agent
        signals = agent.signalReader()

        screen.onInput = { [weak self] in self?.receiveInput($0) }
        screen.onResize = { [process] in process.resize(to: TerminalSize(columns: $0, rows: $1)) }
        process.resize(to: TerminalSize(columns: screen.columns, rows: screen.rows))
        // The task keeps the Session alive until its process has ended.
        Task { for await event in process.events { handle(event) } }
    }

    /// Whether the CLI is still running.
    public var isLive: Bool { status != .stopped }

    /// Whether ending the CLI now could interrupt work. An unknown status counts as work.
    public var isBusy: Bool { isLive && status != .completed && status != .ready }

    /// Whether the CLI ended on its own with an error.
    public var failed: Bool { !isEnding && exit != nil && exit != .code(0) }

    /// Calls `observer` after every change of the status.
    func observeStatus(_ observer: @escaping (SessionStatus) -> Void) {
        statusObservers.append(observer)
    }

    public func answer(_ approval: AgentApproval) {
        guard approval == .approve ? canApprove : canDeny else { return }
        // Another click must not reach whatever the CLI shows next.
        canApprove = false
        canDeny = false
        process.send(agent.keys(for: approval))
    }

    /// Ends the CLI and everything it started.
    public func end() async {
        guard isLive else { return }
        isEnding = true
        await process.terminate()
        // The exit event may still be on its way.
        if status != .stopped { setStatus(.stopped) }
    }

    /// Only closing the item ends the Session. One that the user resumed on a closed item continues.
    func updateItemState(_ new: WorkItemState) {
        if new.isOpen {
            endsWhenIdle = false
        } else if itemState.isOpen, isLive {
            endsWhenIdle = true
        }
        itemState = new
    }

    /// Whether the item is closed but the Session goes on until the user ends it, because the user resumed it on purpose.
    public var continuesOnClosedItem: Bool { isLive && !itemState.isOpen && !endsWhenIdle }

    /// Whether the item was closed and ending the CLI now would not interrupt work.
    var isDueToEnd: Bool { endsWhenIdle && isLive && !isBusy && !isEnding }

    func endWithItem() async {
        guard isDueToEnd else { return }
        endedWithItem = true
        await end()
    }

    /// What the terminal currently shows, as plain text.
    public var screenText: String { screen.text }

    /// Sends text as if it was typed into the terminal.
    public func typed(_ text: String) { receiveInput(Data(text.utf8)) }

    /// Text typed into the terminal, and the emulator's own reports.
    private func receiveInput(_ input: Data) {
        // The approving key acts on the current selection, which typing may have moved to another choice.
        if canApprove, !TerminalReport.isReport(input) { canApprove = false }
        process.send(input)
    }

    private func handle(_ event: TerminalEvent) {
        switch event {
        case .output(let data):
            screen.show(data)
            for signal in signals.read(data) {
                setStatus(status.applying(signal))
                canApprove = status == .waitingForApproval
                canDeny = canApprove
            }
        case .exit(let exit):
            self.exit = exit
            canApprove = false
            canDeny = false
            setStatus(.stopped)
        }
    }

    private func setStatus(_ new: SessionStatus) {
        guard new != status else { return }
        status = new
        statusObservers.forEach { $0(new) }
    }
}
