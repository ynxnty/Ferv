import SwiftUI

/// A line of a diff as it is shown.
public struct DiffRow {
    public enum Style { case hunk, context, addition, deletion }

    let old: Int?
    let new: Int?
    let text: String
    let style: Style

    public init(old: Int?, new: Int?, text: String, style: Style) {
        self.old = old
        self.new = new
        self.text = text
        self.style = style
    }
}

/// One file of a diff. Long diffs stay folded until they are opened.
public struct DiffCard: View {
    let path: String
    let additions: Int
    let deletions: Int
    let rows: [DiffRow]?
    let showLabel: String
    let noDiffLabel: String
    let link: (title: String, url: URL)?
    @State private var expanded: Bool

    private static let foldingLimit = 400

    /// - Parameter rows: Nil if there is no diff to show, for example for binary files.
    public init(
        path: String, additions: Int, deletions: Int, rows: [DiffRow]?, showLabel: String, noDiffLabel: String,
        link: (title: String, url: URL)? = nil
    ) {
        self.path = path
        self.additions = additions
        self.deletions = deletions
        self.rows = rows
        self.showLabel = showLabel
        self.noDiffLabel = noDiffLabel
        self.link = link
        _expanded = State(initialValue: additions + deletions <= Self.foldingLimit)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(path).font(.mono(12)).foregroundStyle(Palette.textStrong).textSelection(.enabled)
                Spacer()
                Text(verbatim: "+\(additions)").foregroundStyle(Palette.success)
                Text(verbatim: "-\(deletions)").foregroundStyle(Palette.danger)
            }
            .font(.mono(11))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Palette.surfaceMuted)
            Divider()
            if let rows {
                if expanded {
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, line in
                                row(line)
                            }
                        }
                    }
                } else {
                    Button(showLabel) { expanded = true }
                        .buttonStyle(SecondaryButtonStyle(size: .small))
                        .padding(16)
                }
            } else {
                HStack(spacing: 12) {
                    Text(noDiffLabel).foregroundStyle(Palette.textMuted)
                    if let link { Link(link.title, destination: link.url) }
                }
                .font(.ui(12))
                .padding(16)
            }
        }
        .card()
    }

    private func row(_ line: DiffRow) -> some View {
        HStack(spacing: 0) {
            number(line.old)
            number(line.new)
            Text(verbatim: line.style == .addition ? "+" : line.style == .deletion ? "-" : " ").frame(width: 16, alignment: .leading)
            Text(verbatim: line.text).fixedSize().textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.mono(11))
        .foregroundStyle(foreground(line.style))
        .padding(.horizontal, 12).padding(.vertical, 2)
        .frame(minWidth: 600, maxWidth: .infinity, alignment: .leading)
        .background(background(line.style))
    }

    private func number(_ value: Int?) -> some View {
        Text(verbatim: value.map(String.init) ?? "")
            .frame(width: 36, alignment: .trailing).padding(.trailing, 8)
            .foregroundStyle(Palette.textFaint)
    }

    private func foreground(_ style: DiffRow.Style) -> Color {
        switch style {
        case .addition: return Palette.diffAddText
        case .deletion: return Palette.diffDelText
        case .context, .hunk: return Palette.textMuted
        }
    }

    private func background(_ style: DiffRow.Style) -> Color {
        switch style {
        case .addition: return Palette.diffAddBg
        case .deletion: return Palette.diffDelBg
        case .hunk: return Palette.subtle
        case .context: return .clear
        }
    }
}
