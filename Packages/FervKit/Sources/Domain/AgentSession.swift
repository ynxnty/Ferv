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

public struct AgentLaunch: Equatable, Sendable {
    public var profile: CLIProfile
    public var executablePath: String
    public var prompt: String
    public var directory: String
    public var size: TerminalSize

    public init(profile: CLIProfile, executablePath: String, prompt: String, directory: String, size: TerminalSize) {
        self.profile = profile
        self.executablePath = executablePath
        self.prompt = prompt
        self.directory = directory
        self.size = size
    }
}

/// Runs the agent CLI in a terminal and interprets it. Devin CLI specifics stay in `AgentClient` (ADR 0001).
public protocol AgentRunner: Sendable {
    func locateExecutable(preferredPath: String?) async -> String?
    func start(_ launch: AgentLaunch) throws -> any TerminalProcess
    func signalReader() -> any AgentSignalReader
    /// The keys that answer an approval request in the CLI's own screen.
    func keys(for approval: AgentApproval) -> Data
}
