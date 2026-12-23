import DesignSystem
import Domain
import SwiftUI

/// The selected item's content.
struct WorkItemDetailPane: View {
    @Environment(WorkItemModel.self) private var model

    var body: some View {
        if let detail = model.detail {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(detail.title)
                            .font(.ui(18, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(model.translate(stateLabel(detail.state)))
                            .font(.ui(10, .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .foregroundStyle(detail.state == .open ? Palette.onPrimary : Palette.textSecondary)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(detail.state == .open ? Palette.primary : Palette.subtle)
                            )
                    }
                    Text("#\(detail.id.number) · \(detail.author)")
                        .font(.mono(11))
                        .foregroundStyle(Palette.textMuted)
                    if !detail.body.isEmpty {
                        Text(detail.body)
                            .font(.ui(13))
                            .foregroundStyle(Palette.textSecondary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    if !detail.comments.isEmpty {
                        Divider()
                        SectionLabel(text: model.translate("Activity"), size: 11)
                        ForEach(detail.comments) { comment in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(comment.author).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                                    Text(comment.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.ui(11))
                                        .foregroundStyle(Palette.textFaint)
                                }
                                Text(comment.body)
                                    .font(.ui(12))
                                    .foregroundStyle(Palette.textSecondary)
                                    .lineSpacing(2)
                                    .textSelection(.enabled)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        } else if model.isLoadingDetail {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(model.translate("Select an item from the list to inspect details"))
                .font(.ui(12))
                .foregroundStyle(Palette.textFaint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func stateLabel(_ state: WorkItemState) -> String {
        switch state {
        case .open: return "Open"
        case .closed: return "Closed"
        case .merged: return "Merged"
        }
    }
}
