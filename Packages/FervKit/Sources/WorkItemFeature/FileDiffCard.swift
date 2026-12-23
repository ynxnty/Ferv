import DesignSystem
import Domain
import SwiftUI

/// One file of a diff. Long diffs stay folded until they are opened.
struct FileDiffCard: View {
    let file: WorkItemFileDiff
    let showLabel: String
    let noDiffLabel: String
    let link: (title: String, url: URL)?
    @State private var expanded: Bool

    private static let foldingLimit = 400

    init(file: WorkItemFileDiff, showLabel: String, noDiffLabel: String, link: (title: String, url: URL)?) {
        self.file = file
        self.showLabel = showLabel
        self.noDiffLabel = noDiffLabel
        self.link = link
        _expanded = State(initialValue: file.additions + file.deletions <= Self.foldingLimit)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(file.path).font(.mono(12)).foregroundStyle(Palette.textStrong).textSelection(.enabled)
                Spacer()
                Text(verbatim: "+\(file.additions)").foregroundStyle(Palette.success)
                Text(verbatim: "-\(file.deletions)").foregroundStyle(Palette.danger)
            }
            .font(.mono(11))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Palette.surfaceMuted)
            Divider()
            if let patch = file.patch {
                if expanded {
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(WorkItemDiffParser.lines(from: patch).enumerated()), id: \.offset) { _, line in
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

    private func row(_ line: WorkItemDiffLine) -> some View {
        HStack(spacing: 0) {
            number(line.oldLineNumber)
            number(line.newLineNumber)
            Text(verbatim: line.kind == .addition ? "+" : line.kind == .deletion ? "-" : " ").frame(width: 16, alignment: .leading)
            Text(verbatim: line.content).fixedSize().textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.mono(11))
        .foregroundStyle(foreground(line.kind))
        .padding(.horizontal, 12).padding(.vertical, 2)
        .frame(minWidth: 600, maxWidth: .infinity, alignment: .leading)
        .background(background(line.kind))
    }

    private func number(_ value: Int?) -> some View {
        Text(verbatim: value.map(String.init) ?? "")
            .frame(width: 36, alignment: .trailing).padding(.trailing, 8)
            .foregroundStyle(Palette.textFaint)
    }

    private func foreground(_ kind: WorkItemDiffLine.Kind) -> Color {
        switch kind {
        case .addition: return Palette.diffAddText
        case .deletion: return Palette.diffDelText
        case .context, .hunk: return Palette.textMuted
        }
    }

    private func background(_ kind: WorkItemDiffLine.Kind) -> Color {
        switch kind {
        case .addition: return Palette.diffAddBg
        case .deletion: return Palette.diffDelBg
        case .hunk: return Palette.subtle
        case .context: return .clear
        }
    }
}
