import Foundation

/// What a running agent reports about itself.
public enum AgentSignal: Equatable, Sendable {
    /// Waiting for input without having finished a task: right after launch, or after a denial.
    case idle
    case working
    case waitingForApproval
    case waitingForAnswer
    case done
    /// A state this version of Ferv does not know.
    case unrecognized(String)
}

/// The state of a Session whose CLI has been launched.
public enum SessionStatus: String, Codable, Equatable, Sendable, CaseIterable {
    /// The agent has not reported a state.
    case unknown
    case running
    case waitingForApproval
    case waitingForAnswer
    /// The agent waits for input, but has not finished a task.
    case ready
    case completed
    /// The CLI has exited.
    case stopped

    public func applying(_ signal: AgentSignal) -> SessionStatus {
        // Whatever the CLI printed last, a process that has exited stays stopped.
        if self == .stopped { return .stopped }
        switch signal {
        case .working: return .running
        case .waitingForApproval: return .waitingForApproval
        case .waitingForAnswer: return .waitingForAnswer
        case .done: return .completed
        case .idle: return self == .completed ? .completed : .ready
        case .unrecognized: return .unknown
        }
    }
}

/// Extracts state signals from terminal output, which arrives in arbitrary pieces.
public protocol AgentSignalReader {
    mutating func read(_ output: Data) -> [AgentSignal]
}

/// The user's reply to an approval request.
public enum AgentApproval: Sendable {
    case approve
    case deny
}

public struct TerminalSize: Equatable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

public enum TerminalExit: Codable, Equatable, Sendable {
    case code(Int32)
    case signal(Int32)
}

public enum TerminalEvent: Equatable, Sendable {
    case output(Data)
    /// Always the last event.
    case exit(TerminalExit)
}

/// A process running in a pseudo terminal.
public protocol TerminalProcess: Sendable {
    /// Output and exit in order. Can be iterated once.
    var events: AsyncStream<TerminalEvent> { get }
    func send(_ input: Data)
    func resize(to size: TerminalSize)
    /// Ends the process and everything it started, and returns once they are gone.
    func terminate() async
}

/// A conversation the agent CLI has stored.
public struct AgentConversation: Equatable, Sendable {
    public let id: String
    public let lastActivityAt: Date

    public init(id: String, lastActivityAt: Date) {
        self.id = id
        self.lastActivityAt = lastActivityAt
    }
}

public struct AgentLaunch: Equatable, Sendable {
    public enum Start: Equatable, Sendable {
        case prompt(String)
        /// Continues a stored conversation. The CLI silently starts a new one if the ID does not exist.
        case resume(conversationID: String)
    }

    public var profile: CLIProfile
    public var executablePath: String
    public var start: Start
    public var directory: String
    public var size: TerminalSize

    public init(profile: CLIProfile, executablePath: String, start: Start, directory: String, size: TerminalSize) {
        self.profile = profile
        self.executablePath = executablePath
        self.start = start
        self.directory = directory
        self.size = size
    }
}

/// Runs the agent CLI in a terminal and interprets it. Devin CLI specifics stay in `AgentClient` (ADR 0001).
public protocol AgentRunner: Sendable {
    func locateExecutable(preferredPath: String?) async -> String?
    func start(_ launch: AgentLaunch) throws -> any TerminalProcess
    /// The conversations stored for a directory, or nil if they cannot be read.
    func conversations(in directory: String, executablePath: String) async -> [AgentConversation]?
    func signalReader() -> any AgentSignalReader
    /// The keys that answer an approval request in the CLI's own screen.
    func keys(for approval: AgentApproval) -> Data
}

/// What Ferv remembers about a launched Session after it is no longer running.
public struct SessionRecord: Codable, Equatable, Sendable, Identifiable {
    public let itemID: WorkItemID
    public let kind: WorkItemKind
    public let profile: CLIProfile
    public let worktree: SavedWorktree
    public var startedAt: Date
    /// The CLI's own ID, known only after it has stored the conversation.
    public var conversationID: String?

    public init(
        itemID: WorkItemID, kind: WorkItemKind, profile: CLIProfile, worktree: SavedWorktree, startedAt: Date,
        conversationID: String? = nil
    ) {
        self.itemID = itemID
        self.kind = kind
        self.profile = profile
        self.worktree = worktree
        self.startedAt = startedAt
        self.conversationID = conversationID
    }

    public var id: WorkItemID { itemID }
}

/// Stores and restores launched Sessions.
public protocol SessionRecordStore {
    func load() -> [SessionRecord]
    func save(_ records: [SessionRecord])
}
