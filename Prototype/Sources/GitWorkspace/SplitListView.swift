import SwiftUI

struct SplitListView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            ItemListColumn()
                .frame(width: 350)
            Divider()
            Group {
                if let item = store.selectedItem {
                    DetailPane(item: item)
                        .id(item.id)
                        .transition(.opacity.combined(with: .offset(x: 8)))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles").font(.ui(18))
                        Text(store.t("Select an item from the list to inspect details")).font(.ui(12))
                    }
                    .foregroundStyle(Palette.textFaint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.surface)
            .animation(.easeOut(duration: 0.2), value: store.selectedItem?.id)
        }
    }
}

struct ItemListColumn: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let items = store.filteredListItems

        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.activeWorkType == .pr ? store.t("Pull Requests") : store.t("Issues"))
                            .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Text(store.t("{{count}} items shown", ["count": items.count]))
                            .font(.ui(11)).foregroundStyle(Palette.textMuted)
                            .contentTransition(.numericText())
                    }
                    Spacer()
                    Button {
                        store.newItemOpen = true
                    } label: { Label(store.t("New"), systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle(size: .small, iconAnimation: .spin))
                }

                SearchField(placeholder: store.t("Filter by title, #id, author..."), text: $store.listQuery)

                PillSegment(options: [
                    PillOption(StateFilter.open, store.t("Open")),
                    PillOption(StateFilter.closedMerged, store.activeWorkType == .pr ? store.t("Merged / Closed") : store.t("Closed")),
                    PillOption(StateFilter.all, store.t("All")),
                ], selection: $store.stateFilter, fill: true)
            }
            .padding(16)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    if items.isEmpty {
                        Text(store.t("No matching items found."))
                            .font(.ui(12)).foregroundStyle(Palette.textMuted)
                            .padding(32)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ItemRow(item: item, selected: store.selectedItem?.id == item.id)
                            .riseIn(delay: Double(min(index, 8)) * 0.028)
                        Divider().opacity(0.8)
                    }
                }
            }
            .scrollIndicators(.never)
            .id("\(store.activeRepo)-\(store.activeWorkType)-\(store.stateFilter)")
        }
        .background(Palette.surface)
    }
}

struct ItemRow: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { store.selectedItemId = item.id }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ItemTypeIcon(type: item.type, state: item.state).padding(.top, 1)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        HStack(spacing: 6) {
                            Text("#\(item.id) · \(item.repoId)").font(.mono(11))
                            if let sess = store.sessions[item.id] { SessionStatusDot(status: sess.status) }
                        }
                        Spacer()
                        Text(item.updatedAt).font(.ui(11))
                    }
                    .foregroundStyle(Palette.textMuted)

                    Text(item.title)
                        .font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if item.type == .pr, let src = item.sourceBranch {
                        BranchFlow(source: src, target: item.targetBranch ?? "main")
                            .foregroundStyle(Palette.textMuted)
                    }

                    HStack {
                        HStack(spacing: 4) {
                            ForEach(item.labels.prefix(3), id: \.self) { Badge(text: $0, size: 10) }
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            CIIcon(status: item.ciStatus)
                            if !item.comments.isEmpty {
                                HStack(spacing: 2) {
                                    Image(systemName: "bubble.left").font(.ui(10))
                                    Text("\(item.comments.count)").font(.ui(11))
                                }
                            }
                        }
                        .foregroundStyle(Palette.textMuted)
                    }
                    .padding(.top, 2)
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
