import DesignSystem
import Domain
import SwiftUI

/// Finds and opens items, repositories, and screens without the mouse.
public struct PaletteView: View {
    @Bindable private var model: PaletteModel
    private let close: () -> Void
    private let open: (PaletteDestination) -> Void

    public init(model: PaletteModel, close: @escaping () -> Void, open: @escaping (PaletteDestination) -> Void) {
        self.model = model
        self.close = close
        self.open = open
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.3).ignoresSafeArea().onTapGesture(perform: close)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.textFaint)
                    CommandField(
                        text: $model.query,
                        placeholder: model.translate("Jump to Pull Request, Issue, Repository, or View...")
                    ) { command in
                        switch command {
                        case .up: model.move(by: -1)
                        case .down: model.move(by: 1)
                        case .submit: if let selected = model.selected { choose(selected) }
                        case .cancel: close()
                        }
                    }
                    Text(verbatim: "esc").font(.mono(10)).foregroundStyle(Palette.textMuted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .card(radius: 4, fill: Palette.surfaceMuted)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                Divider()
                results
            }
            .frame(width: 580)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.surface).shadow(color: .black.opacity(0.25), radius: 30, y: 10))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
            .padding(.top, 70)
        }
    }

    private func choose(_ destination: PaletteDestination) {
        close()
        open(destination)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if model.results.isEmpty {
                        Text(model.translate("No matching items found.")).font(.ui(12)).foregroundStyle(Palette.textMuted).padding(24)
                    }
                    ForEach(model.results) { destination in
                        Button { choose(destination) } label: { row(destination) }
                            .buttonStyle(RowButtonStyle(selected: model.selected == destination))
                            .id(destination.id)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 380)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: model.selected?.id) { _, id in if let id { proxy.scrollTo(id) } }
        }
    }

    private func row(_ destination: PaletteDestination) -> some View {
        HStack(spacing: 8) {
            switch destination {
            case .screen(let screen):
                Image(systemName: icon(screen)).frame(width: 16).foregroundStyle(Palette.textMuted)
                Text(model.translate(screen.title)).foregroundStyle(Palette.textStrong)
                Spacer()
                kind("View")
            case .repository(let repository):
                Image(systemName: "folder").frame(width: 16).foregroundStyle(Palette.textMuted)
                Text(repository.fullName).foregroundStyle(Palette.textStrong)
                Spacer()
                kind("Repository")
            case .item(let item, let repository):
                WorkItemIcon(kind: item.kind, state: item.state).frame(width: 16)
                Text(verbatim: "#\(item.id.number)").font(.mono(12)).foregroundStyle(Palette.textMuted)
                Text(item.title).foregroundStyle(item.state.isOpen ? Palette.textStrong : Palette.textMuted).lineLimit(1)
                Spacer()
                if !item.state.isOpen { kind(item.state.title) }
                Badge(text: repository.name, size: 10)
            }
        }
        .font(.ui(12))
        .padding(.horizontal, 10).padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func kind(_ text: String) -> some View {
        Text(model.translate(text)).font(.ui(10)).foregroundStyle(Palette.textFaint)
    }

    private func icon(_ screen: PaletteDestination.Screen) -> String {
        switch screen {
        case .splitList: return "list.bullet.rectangle"
        case .board: return "rectangle.split.3x1"
        case .settings: return "slider.horizontal.3"
        }
    }
}
