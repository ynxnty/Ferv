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
    /// Whether Return still selects "Allow" in the CLI's approval screen.
    public private(set) var canApprove = false
    public private(set) var isEnding = false

    let screen = TerminalScreen()
    private let process: any TerminalProcess
    private let agent: any AgentRunner
    private var signals: any AgentSignalReader
    @ObservationIgnored private var statusObservers: [(SessionStatus) -> Void] = []

    init(
        id: UUID = UUID(), itemID: WorkItemID, kind: WorkItemKind, profile: CLIProfile, worktree: SavedWorktree,
        startedAt: Date, process: any TerminalProcess, agent: any AgentRunner
    ) {
        self.id = id
        self.itemID = itemID
        self.kind = kind
        self.profile = profile
        self.worktree = worktree
        self.startedAt = startedAt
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

    /// Whether ending the CLI now would interrupt work.
    public var isBusy: Bool { [.running, .waitingForApproval, .waitingForAnswer].contains(status) }

    /// Whether the CLI ended on its own with an error.
    public var failed: Bool { !isEnding && exit != nil && exit != .code(0) }

    /// Calls `observer` after every change of the status.
    func observeStatus(_ observer: @escaping (SessionStatus) -> Void) {
        statusObservers.append(observer)
    }

    public func answer(_ approval: AgentApproval) {
        guard status == .waitingForApproval, approval == .deny || canApprove else { return }
        // Another click must not reach whatever the CLI shows next.
        canApprove = false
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

    /// What the terminal currently shows, as plain text.
    public var screenText: String { screen.text }

    /// Sends text as if it was typed into the terminal.
    public func typed(_ text: String) { receiveInput(Data(text.utf8)) }

    /// Text typed into the terminal, and the emulator's own reports.
    private func receiveInput(_ input: Data) {
        // Moving the selection could turn Return into "Bypass mode".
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
            }
        case .exit(let exit):
            self.exit = exit
            canApprove = false
            setStatus(.stopped)
        }
    }

    private func setStatus(_ new: SessionStatus) {
        guard new != status else { return }
        status = new
        statusObservers.forEach { $0(new) }
    }
}
