import DesignSystem
import Domain
import SwiftUI

/// The list of issues or pull requests next to the selected item.
public struct WorkItemSplitView: View {
    @Environment(WorkItemModel.self) private var model

    public init() {}

    public var body: some View {
        if model.activeRepository == nil {
            Text(model.translate("Select or register a repository from the sidebar."))
                .font(.ui(12))
                .foregroundStyle(Palette.textMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    WorkItemListColumn()
                        .frame(width: min(350, max(280, geometry.size.width * 0.36)))
                    Divider()
                    WorkItemDetailPane()
                        .id(model.selectedItemID)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Palette.surface)
                }
            }
        }
    }
}

struct WorkItemListColumn: View {
    @Environment(WorkItemModel.self) private var model
    @State private var newItem: NewItemModel?

    var body: some View {
        @Bindable var model = model
        let items = model.filteredItems

        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.translate(model.filter.kind.listTitle))
                            .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Text(model.translate("{{count}} items shown", ["count": items.count]))
                            .font(.ui(11)).foregroundStyle(Palette.textMuted)
                            .contentTransition(.numericText())
                    }
                    Spacer()
                    Button { newItem = model.newItem() } label: { Label(model.translate("New"), systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle(size: .small, iconAnimation: .spin))
                        .disabled(model.isOffline)
                        .help(model.isOffline ? model.translate("Not available offline.") : "")
                }

                SearchField(placeholder: model.translate("Filter by title, #id, author..."), text: $model.filter.query)

                PillSegment(options: [
                    PillOption(WorkItemStateFilter.open, model.translate("Open")),
                    PillOption(.closed, model.translate(model.filter.kind == .pullRequest ? "Merged / Closed" : "Closed")),
                    PillOption(.all, model.translate("All")),
                ], selection: $model.filter.state, fill: true)
            }
            .padding(16)

            SyncStatusBar()

            ScrollView {
                LazyVStack(spacing: 0) {
                    if items.isEmpty {
                        Text(model.translate("No matching items found."))
                            .font(.ui(12)).foregroundStyle(Palette.textMuted)
                            .padding(32)
                    }
                    ForEach(items) { item in
                        WorkItemRow(item: item, selected: model.selectedItemID == item.id)
                        Divider().opacity(0.8)
                    }
                }
            }
            .scrollIndicators(.never)
            .id("\(model.activeRepository?.id ?? "")-\(model.filter.kind)-\(model.filter.state)")
        }
        .background(Palette.surface)
        .sheet(item: $newItem) { item in
            NewItemSheet(model: item) { id in Task { await model.showCreated(id, in: item.repository) } }
        }
    }
}

struct WorkItemRow: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.workItemSlots) private var slots
    let item: WorkItemSummary
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        Button {
            Task { await model.openItem(item.id) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                WorkItemIcon(kind: item.kind, state: item.state).padding(.top, 1)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: "#\(item.id.number) · \(item.author)").font(.mono(11)).lineLimit(1)
                        slots.status(item.id)
                        Spacer()
                        Text(model.relativeTime(item.updatedAt)).font(.ui(11))
                    }
                    .foregroundStyle(Palette.textMuted)

                    Text(item.title)
                        .font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let source = item.sourceBranch, let target = item.targetBranch {
                        BranchFlow(source: source, target: target).foregroundStyle(Palette.textMuted)
                    }

                    if !item.labels.isEmpty || item.commentCount > 0 {
                        HStack {
                            ForEach(item.labels.prefix(3), id: \.self) { Badge(text: $0.name, size: 10) }
                            Spacer()
                            if item.commentCount > 0 {
                                Label("\(item.commentCount)", systemImage: "bubble.left")
                                    .labelStyle(.titleAndIcon)
                                    .font(.ui(10))
                                    .foregroundStyle(Palette.textMuted)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Palette.subtle : (hovering ? Palette.surfaceMuted : .clear))
            .overlay(alignment: .leading) {
                Rectangle().fill(selected ? Palette.text : .clear).frame(width: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct WorkItemIcon: View {
    let kind: WorkItemKind
    let state: WorkItemState

    var body: some View {
        Image(systemName: kind == .issue ? "circle.circle" : (state == .merged ? "arrow.triangle.merge" : "arrow.triangle.pull"))
            .font(.ui(13, .medium))
            .foregroundStyle(state.isOpen ? Palette.textStrong : Palette.textFaint)
    }
}
