import DesignSystem
import Domain
import SwiftUI

/// Open issues or pull requests by stage. Stages cannot be changed here (BOARD-1).
public struct BoardView: View {
    @Environment(BoardModel.self) private var model
    private let repository: Repository
    private let items: [WorkItemSummary]
    @Binding private var kind: WorkItemKind
    private let canCreate: Bool
    private let status: (WorkItemID) -> AnyView
    private let create: () -> Void
    private let open: (WorkItemID) -> Void

    /// - Parameters:
    ///   - items: All known items of the repository.
    ///   - status: Shows the state of an item's Session on its card.
    public init(
        repository: Repository, items: [WorkItemSummary], kind: Binding<WorkItemKind>, canCreate: Bool,
        status: @escaping (WorkItemID) -> AnyView, create: @escaping () -> Void, open: @escaping (WorkItemID) -> Void
    ) {
        self.repository = repository
        self.items = items
        _kind = kind
        self.canCreate = canCreate
        self.status = status
        self.create = create
        self.open = open
    }

    public var body: some View {
        let visible = model.visibleItems(in: items, kind: kind)
        VStack(spacing: 0) {
            header(count: visible.count)
            Divider()
            GeometryReader { geometry in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(Stage.allCases) { stage in
                            BoardColumn(stage: stage, items: visible.filter { model.stage(of: $0) == stage }, status: status, open: open)
                        }
                    }
                    .padding(16)
                    .frame(width: max(960, geometry.size.width), height: geometry.size.height)
                }
                .scrollIndicators(.never)
            }
        }
        .background(Palette.appBackground)
    }

    private func header(count: Int) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(model.translate("{{repo}} · Board", ["repo": repository.name]))
                            .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Badge(text: model.translate("{{count}} open", ["count": count]), variant: .secondary)
                    }
                    Text(model.translate("Read-only status overview · Select a card to inspect details"))
                        .font(.ui(11)).foregroundStyle(Palette.textMuted)
                }
                PillSegment(options: [
                    PillOption(WorkItemKind.pullRequest, model.translate("Pull Requests")),
                    PillOption(.issue, model.translate("Issues")),
                ], selection: $kind)
                Spacer(minLength: 12)
                SearchField(placeholder: model.translate("Filter open items..."), text: $model.query).frame(width: 210)
                Button(action: create) { Label(model.translate("New"), systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle(iconAnimation: .spin))
                    .disabled(!canCreate)
            }
            let labels = model.labels(in: items, kind: kind)
            if !labels.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease").font(.ui(11)).foregroundStyle(Palette.textFaint)
                        ForEach(labels, id: \.self) { label in
                            Button(label) { model.label = model.label == label ? nil : label }
                                .buttonStyle(ChoiceButtonStyle(active: model.label == label))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Palette.surface)
    }
}

private struct BoardColumn: View {
    @Environment(BoardModel.self) private var model
    let stage: Stage
    let items: [WorkItemSummary]
    let status: (WorkItemID) -> AnyView
    let open: (WorkItemID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(model.translate(stage.title)).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                CountPill(count: items.count)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(items) { item in
                        BoardCard(item: item, status: status(item.id)) { open(item.id) }
                    }
                    if items.isEmpty {
                        Text(model.translate("No items")).font(.ui(11)).foregroundStyle(Palette.textFaint).padding(.vertical, 24)
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.never)
        }
        .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.subtle.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
    }
}

private struct BoardCard: View {
    @Environment(BoardModel.self) private var model
    let item: WorkItemSummary
    let status: AnyView
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: item.kind == .issue ? "circle.circle" : "arrow.triangle.pull").font(.ui(12))
                    Text(verbatim: "#\(item.id.number)").font(.mono(11))
                    Spacer()
                    status
                }
                .foregroundStyle(Palette.textMuted)
                Text(item.title)
                    .font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.labels.isEmpty {
                    FlowLayout(spacing: 4) { ForEach(item.labels, id: \.self) { Badge(text: $0.name, size: 10) } }
                }
                HStack(spacing: 8) {
                    Text(model.relativeTime(item.updatedAt))
                    if item.commentCount > 0 { Label("\(item.commentCount)", systemImage: "bubble.left").labelStyle(.titleAndIcon) }
                    Spacer()
                    Avatar(initials: WorkItemPerson(login: item.author).initials).help(item.author)
                }
                .font(.ui(11)).foregroundStyle(Palette.textMuted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hovering ? Palette.textFaint : Palette.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// The stage of an open item, for the metadata sidebar of its details.
public struct StageSection: View {
    @Environment(BoardModel.self) private var model
    private let item: WorkItemSummary

    public init(item: WorkItemSummary) {
        self.item = item
    }

    public var body: some View {
        if item.state.isOpen {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: model.translate("Board Stage"), icon: "square.3.layers.3d", size: 11)
                if item.kind == .issue {
                    Picker("", selection: Binding(get: { model.stage(of: item) }, set: { model.setStage($0, forIssue: item.id) })) {
                        ForEach(Stage.allCases) { Text(model.translate($0.title)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } else {
                    Text(model.translate(model.stage(of: item).title)).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                        .help(model.translate("Follows from the reviews on GitHub"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 16)
        }
    }
}
