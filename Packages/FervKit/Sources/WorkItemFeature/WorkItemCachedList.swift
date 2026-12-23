import DesignSystem
import Domain
import SwiftUI

/// Temporary browser for cached items until the split list view replaces it.
public struct WorkItemCachedList: View {
    @Environment(WorkItemModel.self) private var model

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            if let repository = model.activeRepository {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(repository.fullName)
                            .font(.ui(14, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(model.translate("{{count}} cached items", ["count": model.summaries.count]))
                            .font(.ui(11))
                            .foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                SyncStatusBar()
                Divider()
                HStack(spacing: 0) {
                    itemList
                        .frame(width: 360)
                    Divider()
                    detailPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Text(model.translate("Select or register a repository from the sidebar."))
                    .font(.ui(12))
                    .foregroundStyle(Palette.textMuted)
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface)
    }

    @ViewBuilder
    private var itemList: some View {
        if model.summaries.isEmpty {
            Text(model.translate("No cached items yet."))
                .font(.ui(12))
                .foregroundStyle(Palette.textMuted)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.summaries) { item in
                        Button {
                            Task { await model.openItem(item.id) }
                        } label: {
                            row(item)
                        }
                        .buttonStyle(RowButtonStyle(selected: model.selectedItemID == item.id, cornerRadius: 0))
                        Divider()
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private var detailPane: some View {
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

    private func row(_ item: WorkItemSummary) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.kind == .pullRequest ? "arrow.triangle.pull" : "circle.circle")
                .font(.ui(12))
                .foregroundStyle(Palette.textMuted)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("#\(item.id.number) · \(item.id.repository)")
                        .font(.mono(11))
                        .foregroundStyle(Palette.textMuted)
                    Text(model.translate(stateLabel(item.state)))
                        .font(.ui(10, .medium))
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.ui(10))
                        .foregroundStyle(Palette.textFaint)
                }
                Text(item.title)
                    .font(.ui(12, .semibold))
                    .foregroundStyle(Palette.textStrong)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !item.labels.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(item.labels, id: \.self) { label in
                            Badge(text: label.name, size: 10)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func stateLabel(_ state: WorkItemState) -> String {
        switch state {
        case .open: return "Open"
        case .closed: return "Closed"
        case .merged: return "Merged"
        }
    }
}
