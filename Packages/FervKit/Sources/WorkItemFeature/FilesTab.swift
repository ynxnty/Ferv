import DesignSystem
import Domain
import SwiftUI

struct FilesTab: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemDetail

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if item.files.isEmpty {
                    Text(model.translate("No file diffs available for preview.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                        .padding(.vertical, 32)
                }
                ForEach(item.files) { file in
                    DiffCard(
                        path: file.path, additions: file.additions, deletions: file.deletions, rows: file.rows,
                        showLabel: model.translate("Show diff"),
                        noDiffLabel: model.translate("GitHub does not provide this diff."),
                        link: file.url(pullRequestURL: item.url).map { (model.translate("Open on GitHub"), $0) }
                    )
                }
            }
            .padding(24)
        }
    }
}

extension WorkItemFileDiff {
    /// The lines to show in a `DiffCard`.
    var rows: [DiffRow]? {
        patch.map { patch in
            WorkItemDiffParser.lines(from: patch).map { line in
                let style: DiffRow.Style
                switch line.kind {
                case .hunk: style = .hunk
                case .context: style = .context
                case .addition: style = .addition
                case .deletion: style = .deletion
                }
                return DiffRow(old: line.oldLineNumber, new: line.newLineNumber, text: line.content, style: style)
            }
        }
    }
}
