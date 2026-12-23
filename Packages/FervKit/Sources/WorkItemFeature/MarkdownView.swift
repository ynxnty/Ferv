import DesignSystem
import Domain
import SwiftUI

/// Renders GitHub-flavored Markdown.
public struct MarkdownView: View {
    private let document: MarkdownDocument
    private let size: CGFloat
    private let onToggle: ((MarkdownTask, _ done: Bool) -> Void)?

    /// - Parameter onToggle: Makes the checkboxes of task lists clickable.
    public init(_ text: String, size: CGFloat = 13, onToggle: ((MarkdownTask, _ done: Bool) -> Void)? = nil) {
        document = MarkdownDocument(text)
        self.size = size
        self.onToggle = onToggle
    }

    public var body: some View {
        MarkdownBlocks(blocks: document.blocks, size: size, onToggle: onToggle)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlocks: View {
    let blocks: [MarkdownBlock]
    let size: CGFloat
    let onToggle: ((MarkdownTask, _ done: Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .font(.ui(size))
        .foregroundStyle(Palette.textSecondary)
        .lineSpacing(3)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(MarkdownInline.render(text, size: headingSize(level)))
                .font(.ui(headingSize(level), .semibold))
                .foregroundStyle(Palette.text)
                .padding(.top, 6)
        case .paragraph(let text):
            Text(MarkdownInline.render(text, size: size))
        case .listItem(let level, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                markerView(marker, text: text)
                Text(MarkdownInline.render(text, size: size))
            }
            .padding(.leading, CGFloat(level) * 18 + 4)
        case .code(_, let text):
            ScrollView(.horizontal) {
                Text(text)
                    .font(.mono(size - 1))
                    .foregroundStyle(Palette.textStrong)
                    .fixedSize()
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Palette.subtle))
        case .quote(let blocks):
            // Type erasure ends the recursion of the view type.
            AnyView(MarkdownBlocks(blocks: blocks, size: size, onToggle: onToggle))
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.borderStrong).frame(width: 3) }
                .opacity(0.85)
        case .table(let header, let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    row(header, isHeader: true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                        row(cells, isHeader: false)
                    }
                }
                .overlay(Rectangle().strokeBorder(Palette.border))
            }
        case .divider:
            Rectangle().fill(Palette.border).frame(height: 1).padding(.vertical, 4)
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return size + 5
        case 2: return size + 3
        case 3: return size + 1
        default: return size
        }
    }

    @ViewBuilder
    private func markerView(_ marker: MarkdownListMarker, text: String) -> some View {
        switch marker {
        case .bullet: Text(verbatim: "•")
        case .number(let number): Text(verbatim: "\(number).").monospacedDigit()
        case .task(let done, let line):
            let box = Image(systemName: done ? "checkmark.square.fill" : "square")
                .foregroundStyle(done ? Palette.success : Palette.textFaint)
            if let onToggle {
                Button { onToggle(MarkdownTask(line: line, text: text), !done) } label: { box }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text)
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityValue(done ? "1" : "0")
            } else {
                box
            }
        }
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                Text(MarkdownInline.render(cell, size: size - 1))
                    .font(.ui(size - 1, isHeader ? .semibold : .regular))
                    .frame(maxWidth: 420, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(isHeader ? Palette.subtle : .clear)
                    .border(Palette.border, width: 0.5)
            }
        }
    }
}

/// Inline Markdown: emphasis, code, links, and bare URLs.
enum MarkdownInline {
    static func render(_ text: String, size: CGFloat) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let source = prepare(text)
        guard var result = try? AttributedString(markdown: source, options: options) else { return AttributedString(text) }
        for run in result.runs where run.inlinePresentationIntent?.contains(.code) == true {
            result[run.range].font = .mono(size - 1)
            result[run.range].backgroundColor = Palette.subtle
        }
        linkBareURLs(in: &result)
        return result
    }

    /// GitHub renders HTML; here tags are dropped and images become links. Inline code is left alone.
    private static func prepare(_ text: String) -> String {
        text.components(separatedBy: "`").enumerated().map { index, part in
            guard index.isMultiple(of: 2) else { return part }
            return part
                .replacing(/<!--.*?-->/.dotMatchesNewlines(), with: "")
                .replacing(/<br\s*\/?>/.ignoresCase(), with: "\n")
                .replacing(/<img\s[^>]*?src="([^"]+)"[^>]*>/.ignoresCase()) { "[🖼](\($0.1))" }
                .replacing(/!\[([^\]]*)\]/) { "[🖼 \($0.1)]" }
                .replacing(/<\/?[a-zA-Z][a-zA-Z0-9-]*(\s[^>]*)?>/, with: "")
        }.joined(separator: "`")
    }

    private static func linkBareURLs(in result: inout AttributedString) {
        let text = String(result.characters)
        guard text.contains("://"), let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, url.scheme == "https" || url.scheme == "http",
                  let range = Range(match.range, in: text) else { continue }
            let start = text.distance(from: text.startIndex, to: range.lowerBound)
            let length = text.distance(from: range.lowerBound, to: range.upperBound)
            let lower = result.index(result.startIndex, offsetByCharacters: start)
            let upper = result.index(lower, offsetByCharacters: length)
            if result[lower..<upper].runs.allSatisfy({ $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true }) {
                result[lower..<upper].link = url
            }
        }
    }
}
