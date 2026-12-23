import Foundation

public enum MarkdownListMarker: Equatable, Sendable {
    case bullet
    case number(Int)
    /// `line` is the zero-based line in the source text, so the task can be changed there.
    case task(done: Bool, line: Int)
}

public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(level: Int, marker: MarkdownListMarker, text: String)
    case code(language: String?, text: String)
    case quote([MarkdownBlock])
    case table(header: [String], rows: [[String]])
    case divider
}

/// Splits GitHub-flavored Markdown into blocks. Inline styles stay in the text of each block.
public struct MarkdownDocument: Equatable, Sendable {
    public let blocks: [MarkdownBlock]

    public init(_ text: String) {
        let lines = Self.lines(of: text).enumerated().map { Line(number: $0.offset, text: $0.element) }
        var parser = Parser(lines: lines)
        blocks = parser.parse()
    }

    /// The lines that task line numbers refer to.
    static func lines(of text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }
}

private struct Line {
    let number: Int
    var text: String

    var indent: Int { text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } }
    var trimmed: String { text.trimmingCharacters(in: .whitespaces) }

    func dropping(indent: Int) -> String {
        var remaining = indent
        return String(text.drop { character in
            guard remaining > 0, character == " " || character == "\t" else { return false }
            remaining -= character == "\t" ? 4 : 1
            return true
        })
    }
}

private struct Parser {
    let lines: [Line]
    private var index = 0
    private var blocks: [MarkdownBlock] = []
    private var paragraph: [String] = []
    /// Indentation of the content of each open list level.
    private var listIndents: [Int] = []

    init(lines: [Line]) {
        self.lines = lines
    }

    mutating func parse() -> [MarkdownBlock] {
        while index < lines.count {
            let line = lines[index]
            let text = line.trimmed
            if text.isEmpty {
                flushParagraph()
                index += 1
            } else if text.hasPrefix("<!--") {
                skipComment()
            } else if let fence = fence(text) {
                flushParagraph()
                parseCode(fence: fence, indent: line.indent, language: String(text.dropFirst(fence.count)))
            } else if !paragraph.isEmpty, let mark = text.first, "=-".contains(mark), text.allSatisfy({ $0 == mark }) {
                blocks.append(.heading(level: mark == "=" ? 1 : 2, text: paragraph.joined(separator: " ")))
                paragraph = []
                index += 1
            } else if text.hasPrefix(">") {
                flushParagraph()
                parseQuote()
            } else if let heading = heading(text) {
                flushParagraph()
                listIndents = []
                blocks.append(heading)
                index += 1
            } else if isDivider(text) {
                flushParagraph()
                listIndents = []
                blocks.append(.divider)
                index += 1
            } else if let item = listItem(line) {
                flushParagraph()
                blocks.append(item)
                index += 1
            } else if paragraph.isEmpty, let header = tableHeader() {
                parseTable(header: header)
            } else {
                appendText(line)
                index += 1
            }
        }
        flushParagraph()
        return blocks
    }

    private mutating func appendText(_ line: Line) {
        // A line directly below a list item continues it.
        if paragraph.isEmpty, index > 0, !lines[index - 1].trimmed.isEmpty,
           case .listItem(let level, let marker, let text) = blocks.last {
            blocks[blocks.count - 1] = .listItem(level: level, marker: marker, text: text + "\n" + line.trimmed)
            return
        }
        if paragraph.isEmpty, line.indent < (listIndents.first ?? 0) { listIndents = [] }
        paragraph.append(line.trimmed)
    }

    private mutating func flushParagraph() {
        guard !paragraph.isEmpty else { return }
        blocks.append(.paragraph(paragraph.joined(separator: "\n")))
        paragraph = []
    }

    private mutating func skipComment() {
        while index < lines.count {
            let text = lines[index].text
            index += 1
            if text.contains("-->") { return }
        }
    }

    private func fence(_ text: String) -> String? {
        for character in ["`", "~"] as [Character] {
            let fence = String(text.prefix { $0 == character })
            if fence.count >= 3, character == "~" || !text.dropFirst(fence.count).contains("`") { return fence }
        }
        return nil
    }

    private mutating func parseCode(fence: String, indent: Int, language: String) {
        var content: [String] = []
        index += 1
        while index < lines.count {
            let line = lines[index]
            index += 1
            let text = line.trimmed
            if text.count >= fence.count, text.allSatisfy({ $0 == fence.first }) { break }
            content.append(line.dropping(indent: indent))
        }
        let name = language.trimmingCharacters(in: .whitespaces)
        blocks.append(.code(language: name.isEmpty ? nil : name, text: content.joined(separator: "\n")))
    }

    private mutating func parseQuote() {
        var quoted: [Line] = []
        while index < lines.count, lines[index].trimmed.hasPrefix(">") {
            var text = String(lines[index].trimmed.dropFirst())
            if text.hasPrefix(" ") { text.removeFirst() }
            quoted.append(Line(number: lines[index].number, text: text))
            index += 1
        }
        listIndents = []
        var parser = Parser(lines: quoted)
        blocks.append(.quote(parser.parse()))
    }

    private func heading(_ text: String) -> MarkdownBlock? {
        let level = text.prefix { $0 == "#" }.count
        guard (1...6).contains(level) else { return nil }
        let rest = text.dropFirst(level)
        guard rest.isEmpty || rest.first == " " else { return nil }
        return .heading(level: level, text: rest.trimmingCharacters(in: .whitespaces))
    }

    private func isDivider(_ text: String) -> Bool {
        let marks = text.filter { $0 != " " }
        return marks.count >= 3 && ["-", "*", "_"].contains { mark in marks.allSatisfy { $0 == mark } }
    }

    private mutating func listItem(_ line: Line) -> MarkdownBlock? {
        let text = line.trimmed
        let markerLength: Int
        var marker: MarkdownListMarker
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        if let first = text.first, "-*+".contains(first) {
            marker = .bullet
            markerLength = 1
        } else if let number = Int(digits), digits.count <= 9, let end = text.dropFirst(digits.count).first, ".)".contains(end) {
            marker = .number(number)
            markerLength = digits.count + 1
        } else {
            return nil
        }
        let rest = text.dropFirst(markerLength)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }

        var content = rest.trimmingCharacters(in: .whitespaces)
        for (box, done) in [("[ ]", false), ("[x]", true), ("[X]", true)] where content.hasPrefix(box) {
            let label = content.dropFirst(box.count)
            guard label.first == " " else { continue }
            marker = .task(done: done, line: line.number)
            content = label.trimmingCharacters(in: .whitespaces)
            break
        }

        while let last = listIndents.last, line.indent < last { listIndents.removeLast() }
        let level = listIndents.count
        listIndents.append(line.indent + markerLength + 1)
        return .listItem(level: level, marker: marker, text: content)
    }

    // MARK: - Tables

    private func tableHeader() -> [String]? {
        guard lines[index].text.contains("|"), index + 1 < lines.count else { return nil }
        let separator = cells(lines[index + 1].trimmed)
        let header = cells(lines[index].trimmed)
        guard lines[index + 1].text.contains("|"), separator.count == header.count, separator.allSatisfy({ cell in
            cell.contains("-") && cell.allSatisfy { "-: ".contains($0) }
        }) else { return nil }
        return header
    }

    private mutating func parseTable(header: [String]) {
        index += 2
        var rows: [[String]] = []
        while index < lines.count, lines[index].text.contains("|") {
            let row = cells(lines[index].trimmed).prefix(header.count)
            rows.append(row + Array(repeating: "", count: header.count - row.count))
            index += 1
        }
        blocks.append(.table(header: header, rows: rows))
    }

    private func cells(_ text: String) -> [String] {
        var cells = [""]
        var escaped = false
        for character in text {
            if character == "|", !escaped {
                cells.append("")
            } else {
                if character == "|" { cells[cells.count - 1].removeLast() }
                cells[cells.count - 1].append(character)
            }
            escaped = character == "\\" && !escaped
        }
        cells = cells.map { $0.trimmingCharacters(in: .whitespaces) }
        if cells.first == "" { cells.removeFirst() }
        if cells.count > 1, cells.last == "" { cells.removeLast() }
        return cells
    }
}
