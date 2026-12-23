import DesignSystem
import Domain
import SwiftUI

/// The selected item: its header, tabs, and metadata.
public struct WorkItemDetailPane: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.workItemSlots) private var slots
    private let onClose: (() -> Void)?

    /// - Parameter onClose: Adds a close button, for places where the details cover something else.
    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    public var body: some View {
        content.overlay(alignment: .topTrailing) {
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .padding(.top, 10).padding(.trailing, 14)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let detail = model.detail {
            VStack(spacing: 0) {
                WorkItemDetailHeader(item: detail)
                Divider()
                // The overview shows it next to the comment field.
                if model.visibleDetailTab != .overview, let failure = model.changeFailures[detail.id] {
                    Label(failure, systemImage: "exclamationmark.triangle").font(.ui(12)).foregroundStyle(Palette.danger)
                        .textSelection(.enabled)
                        .padding(.horizontal, 24).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                switch model.visibleDetailTab {
                case .overview: OverviewTab(item: detail)
                case .session:
                    if let session = slots.session(detail) { session } else { OverviewTab(item: detail) }
                case .commits: CommitsTab(item: detail)
                case .files: FilesTab(item: detail)
                }
            }
            .background(Palette.surface)
        } else if model.isLoadingDetail {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.selectedItemID != nil {
            message("wifi.slash", model.failureReason ?? model.translate("This item could not be loaded."))
        } else {
            message("sparkles", model.translate("Select an item from the list to inspect details"))
        }
    }

    private func message(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.ui(18))
            Text(text).font(.ui(12)).multilineTextAlignment(.center)
        }
        .foregroundStyle(Palette.textFaint)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WorkItemDetailHeader: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.workItemSlots) private var slots
    let item: WorkItemDetail
    @Namespace private var tabs

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(item.id.repository).fontWeight(.medium).foregroundStyle(Palette.textSecondary)
                Text(verbatim: "/")
                Text(model.translate(item.kind.listTitle))
                Text(verbatim: "/")
                if let url = URL(string: item.url) {
                    Link(destination: url) {
                        HStack(spacing: 3) {
                            Text(verbatim: "#\(item.id.number)").font(.mono(12))
                            Image(systemName: "arrow.up.right").font(.ui(9))
                        }
                    }
                    .foregroundStyle(Palette.textStrong)
                    .help(model.translate("Open on GitHub"))
                }
                Spacer()
            }
            .font(.ui(12))
            .foregroundStyle(Palette.textMuted)
            .frame(minHeight: 24)
            .padding(.bottom, 6)

            // The buttons move below the title when there is too little room for both.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    title.frame(minWidth: 320, alignment: .leading)
                    Spacer(minLength: 0)
                    actions
                }
                VStack(alignment: .leading, spacing: 10) {
                    title
                    actions
                }
            }
            HStack(spacing: 8) {
                Text(item.author).fontWeight(.medium).foregroundStyle(Palette.textStrong)
                Text(model.translate("opened {{time}}", ["time": model.relativeTime(item.createdAt)]))
                if let source = item.sourceBranch, let target = item.targetBranch {
                    Text(verbatim: "·")
                    BranchFlow(source: source, target: target, size: 11)
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.subtle))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border))
                }
            }
            .font(.ui(12)).foregroundStyle(Palette.textMuted)
            .padding(.top, 6)

            HStack(spacing: 20) {
                tab(.overview, "Overview", count: item.comments.count)
                if slots.session(item) != nil { tab(.session, "Session", icon: "terminal") }
                if item.kind == .pullRequest {
                    tab(.commits, "Commits", icon: "smallcircle.filled.circle", count: item.commits.count)
                    tab(.files, "Files Changed", icon: "plusminus", count: item.files.count)
                }
                Spacer()
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(item.title).font(.ui(18, .semibold)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Badge(text: model.translate(item.state.title), variant: item.state.isOpen ? .solid : .secondary).fixedSize()
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            slots.actions(item)
            if item.kind == .pullRequest, item.state.isOpen { ReviewButton(item: item) }
            ClosingButtons(item: item)
        }
        .fixedSize()
    }

    private func tab(_ tab: WorkItemDetailTab, _ title: String, icon: String? = nil, count: Int? = nil) -> some View {
        let active = model.visibleDetailTab == tab
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.detailTab = tab }
        } label: {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    if let icon { Image(systemName: icon).font(.ui(11)) }
                    Text(model.translate(title))
                    if let count { CountPill(count: count) }
                    if tab == .session { slots.status(item.id) }
                }
                .font(.ui(12, .medium))
                .foregroundStyle(active ? Palette.text : Palette.textMuted)
                ZStack {
                    Rectangle().fill(.clear).frame(height: 2)
                    if active {
                        Rectangle().fill(Palette.text).frame(height: 2).matchedGeometryEffect(id: "tab", in: tabs)
                    }
                }
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension WorkItemState {
    var title: String {
        switch self {
        case .open: return "Open"
        case .closed: return "Closed"
        case .merged: return "Merged"
        }
    }
}
