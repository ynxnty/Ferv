import SwiftUI

/// Read-only status overview. Stage changes happen only from the detail pane.
struct BoardView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let items = store.filteredBoardItems

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(store.t("{{repo}} · Board", ["repo": store.repo(store.activeRepo).name]))
                            .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Badge(text: store.t("{{count}} open", ["count": items.count]), variant: .secondary)
                    }
                    Text(store.t("Read-only status overview · Select a card to inspect details"))
                        .font(.ui(11)).foregroundStyle(Palette.textMuted)
                }

                PillSegment(options: [
                    PillOption(WorkType.pr, store.t("Pull Requests")),
                    PillOption(WorkType.issue, store.t("Issues")),
                ], selection: $store.activeWorkType)

                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease").font(.ui(11)).foregroundStyle(Palette.textFaint)
                    ForEach(MockData.allLabels, id: \.self) { label in
                        let active = store.boardLabelFilter == label
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { store.boardLabelFilter = active ? nil : label }
                        } label: {
                            Text(label).font(.ui(11, .medium))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(active ? Palette.onPrimary : Palette.textMuted)
                                .background(RoundedRectangle(cornerRadius: 5).fill(active ? Palette.primary : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.border).frame(width: 1) }

                Spacer(minLength: 12)

                SearchField(placeholder: store.t("Filter open items..."), text: $store.boardQuery).frame(width: 210)
                Button { store.newItemOpen = true } label: { Label(store.t("New"), systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle(iconAnimation: .spin))
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Palette.surface)

            Divider()

            GeometryReader { geo in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(Array(KanbanStage.allCases.enumerated()), id: \.element) { colIndex, stage in
                            BoardColumn(stage: stage, items: items.filter { $0.stage == stage }, colIndex: colIndex)
                        }
                    }
                    .padding(16)
                    .frame(width: max(960, geo.size.width), height: geo.size.height)
                }
                .scrollIndicators(.never)
            }
            .id("\(store.activeRepo)-\(store.activeWorkType)")
        }
        .background(Palette.appBackground)
    }
}

struct BoardColumn: View {
    @Environment(AppStore.self) private var store
    let stage: KanbanStage
    let items: [WorkItem]
    let colIndex: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(store.t(stage.title)).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Text("\(items.count)")
                    .font(.mono(10, .semibold)).foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Palette.selection))
                    .contentTransition(.numericText())
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        BoardCard(item: item)
                            .riseIn(delay: Double(colIndex) * 0.045 + Double(min(index, 8)) * 0.03)
                    }
                    if items.isEmpty {
                        Text(store.t("No items")).font(.ui(11)).foregroundStyle(Palette.textFaint).padding(.vertical, 24)
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.never)
        }
        .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(light: NSColor(hex: Zinc.c100, alpha: 0.7), dark: NSColor(hex: Zinc.c900, alpha: 0.5))))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
        .riseIn(delay: Double(colIndex) * 0.045)
    }
}

struct BoardCard: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    ItemTypeIcon(type: item.type, state: item.state, size: 12)
                    Text("#\(item.id) · \(item.repoId)").font(.mono(11))
                }
                Spacer()
                HStack(spacing: 6) {
                    if let sess = store.sessions[item.id] { SessionStatusDot(status: sess.status) }
                    CIIcon(status: item.ciStatus)
                }
            }
            .foregroundStyle(Palette.textMuted)
            .padding(.bottom, 6)

            Text(item.title)
                .font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                .underline(hovering)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)

            FlowLayout(spacing: 4) {
                ForEach(item.labels, id: \.self) { Badge(text: $0, size: 10) }
            }
            .padding(.bottom, 12)

            Divider().opacity(0.6)
            HStack {
                HStack(spacing: 8) {
                    Text(item.updatedAt)
                    if !item.comments.isEmpty {
                        HStack(spacing: 2) {
                            Image(systemName: "bubble.left").font(.ui(10))
                            Text("\(item.comments.count)")
                        }
                    }
                }
                .font(.ui(11)).foregroundStyle(Palette.textMuted)
                Spacer()
                Avatar(initials: item.authorInitials)
            }
            .padding(.top, 8)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 8).fill(Palette.surface)
                .shadow(color: .black.opacity(hovering ? 0.10 : 0.04), radius: hovering ? 8 : 1, y: hovering ? 4 : 1)
        )
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hovering ? Palette.textFaint : Palette.border))
        .offset(y: hovering ? -2 : 0)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hovering)
        .onTapGesture { store.sheetItemId = item.id }
    }
}
