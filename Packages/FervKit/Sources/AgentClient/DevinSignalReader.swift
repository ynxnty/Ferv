import Domain
import Foundation

/// Reads the state signals Devin CLI writes to the terminal (ADR 0004):
/// `ESC ] 7501 ; state=blocked:kind=permission:app=devin:msg=<Base64>`, ended by BEL or `ESC \`.
struct DevinSignalReader: AgentSignalReader {
    private enum State { case text, escape, command, commandEscape }

    private static let prefix = Array("7501;".utf8)
    /// Longer commands are not signals. The limit keeps a missing terminator from using up memory.
    private static let limit = 64 * 1024

    private var state = State.text
    private var command: [UInt8] = []

    mutating func read(_ output: Data) -> [AgentSignal] {
        var signals: [AgentSignal] = []
        for byte in output {
            switch (state, byte) {
            case (_, 0x18), (_, 0x1A): // CAN and SUB abort a sequence.
                state = .text
            case (.text, 0x1B):
                state = .escape
            case (.text, _):
                break
            case (.escape, UInt8(ascii: "]")):
                state = .command
                command = []
            case (.escape, 0x1B):
                break
            case (.escape, _):
                state = .text
            case (.command, 0x07):
                if let signal = Self.signal(command) { signals.append(signal) }
                state = .text
            case (.command, 0x1B):
                state = .commandEscape
            case (.command, _):
                if command.count < Self.limit { command.append(byte) }
            case (.commandEscape, UInt8(ascii: "\\")):
                if let signal = Self.signal(command) { signals.append(signal) }
                state = .text
            case (.commandEscape, UInt8(ascii: "]")): // A new command cuts off the unfinished one.
                state = .command
                command = []
            case (.commandEscape, _):
                state = .text
            }
        }
        return signals
    }

    private static func signal(_ command: [UInt8]) -> AgentSignal? {
        guard command.count < limit, command.starts(with: prefix) else { return nil }
        var fields: [String: String] = [:]
        for field in String(decoding: command.dropFirst(prefix.count), as: UTF8.self).split(separator: ":") {
            let parts = field.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2, fields[parts[0]] == nil { fields[parts[0]] = parts[1] }
        }
        guard let state = fields["state"] else { return nil }
        switch (state, fields["kind"]) {
        case ("idle", _): return .idle
        case ("working", _): return .working
        case ("done", _): return .done
        case ("blocked", "permission"): return .waitingForApproval
        case ("blocked", "question"): return .waitingForAnswer
        case ("blocked", let kind): return .unrecognized("blocked:\(kind ?? "")")
        default: return .unrecognized(state)
        }
    }
}
