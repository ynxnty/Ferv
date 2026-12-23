import DesignSystem
import Domain
import SwiftUI

/// Shows the last sync time, failures, and a manual refresh control.
public struct SyncStatusBar: View {
    @Environment(WorkItemModel.self) private var model

    public init() {}

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            statusIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(model.syncStatusText)
                    .font(.ui(12, .medium))
                    .foregroundStyle(Palette.textStrong)
                if let reason = model.failureReason {
                    Text(reason)
                        .font(.ui(11))
                        .foregroundStyle(model.isOffline ? Palette.warningText : Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let repository = model.activeRepository {
                Button {
                    Task { await model.sync(repository: repository, trigger: .manual) }
                } label: {
                    Label(model.translate("Refresh"), systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, isActive: model.isSyncing)
                }
                .buttonStyle(SecondaryButtonStyle(size: .small))
                .disabled(model.isSyncing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceMuted)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if model.isOffline {
            Image(systemName: "wifi.slash")
                .font(.ui(12, .semibold))
                .foregroundStyle(Palette.warningText)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.warningBg))
        } else if model.syncFailure != nil {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.ui(11))
                .foregroundStyle(Palette.danger)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.dangerBg))
        } else if model.isSyncing {
            ProgressView()
                .controlSize(.small)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.ui(12))
                .foregroundStyle(Palette.success)
                .frame(width: 20, height: 20)
        }
    }
}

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
