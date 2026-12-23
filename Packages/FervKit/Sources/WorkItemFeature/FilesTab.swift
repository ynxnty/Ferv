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
                    FileDiffCard(
                        file: file,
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
