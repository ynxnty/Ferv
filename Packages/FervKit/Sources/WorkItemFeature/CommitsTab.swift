import DesignSystem
import Domain
import SwiftUI

struct CommitsTab: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemDetail

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if item.commits.isEmpty {
                    Text(model.translate("No commits recorded.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                        .padding(.vertical, 32)
                }
                ForEach(item.commits) { commit in
                    HStack(spacing: 12) {
                        Image(systemName: "smallcircle.filled.circle").foregroundStyle(Palette.textFaint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(commit.summary).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong).lineLimit(1)
                            Text(model.translate(
                                "{{author}} committed {{time}}",
                                ["author": commit.author, "time": model.relativeTime(commit.date)]
                            ))
                            .font(.ui(11)).foregroundStyle(Palette.textMuted)
                        }
                        Spacer()
                        Text(commit.shortSHA).font(.mono(11)).foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.subtle))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border))
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .card()
                    .help(commit.message)
                }
            }
            .padding(24)
        }
    }
}
