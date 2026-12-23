import Foundation

/// One checkbox of a checklist, as it was shown to the user.
public struct MarkdownTask: Equatable, Hashable, Sendable {
    /// The zero-based line in the text it was read from.
    public let line: Int
    public let text: String

    public init(line: Int, text: String) {
        self.line = line
        self.text = text
    }

    /// Sets the checkbox in a text that may have been edited since.
    /// Returns nil if it is not certain which line is meant. Everything else in the text stays as it is.
    public func setting(done: Bool, in latest: String) -> String? {
        let tasks = Self.tasks(in: latest)
        let sameText = tasks.filter { $0.task.text == text }
        guard let match = sameText.first(where: { $0.task.line == line }) ?? (sameText.count == 1 ? sameText[0] : nil) else { return nil }
        if match.done == done { return latest }

        var lines = latest.components(separatedBy: "\n")
        let index = match.task.line
        guard let box = lines[index].range(of: #"\[[ xX]\]"#, options: .regularExpression) else { return nil }
        lines[index].replaceSubrange(box, with: done ? "[x]" : "[ ]")
        return lines.joined(separator: "\n")
    }

    private static func tasks(in text: String) -> [(task: MarkdownTask, done: Bool)] {
        func collect(_ blocks: [MarkdownBlock]) -> [(task: MarkdownTask, done: Bool)] {
            blocks.flatMap { block -> [(task: MarkdownTask, done: Bool)] in
                switch block {
                case .listItem(_, .task(let done, let line), let text): return [(MarkdownTask(line: line, text: text), done)]
                case .quote(let blocks): return collect(blocks)
                default: return []
                }
            }
        }
        return collect(MarkdownDocument(text).blocks)
    }
}
