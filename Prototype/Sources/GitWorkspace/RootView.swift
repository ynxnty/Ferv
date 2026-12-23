import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var store = store

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            // The detail column can lay out content at its ideal height (ScrollViews report their full
            // content height). Pin it to the available size so it never grows past the window.
            GeometryReader { geo in
            ZStack {
                if store.viewMode == .split {
                    SplitListView()
                        .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                                                removal: .opacity))
                } else {
                    BoardView()
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                removal: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.9), value: store.viewMode)
            .frame(width: geo.size.width, height: geo.size.height)
            }
            .background(Palette.appBackground)
            .toolbar { toolbarContent }
        }
        .overlay { boardSheetOverlay }
        .overlay { if store.cmdOpen { CommandPalette().transition(.opacity) } }
        .sheet(isPresented: $store.settingsOpen) { SettingsSheet().themed(store) }
        .sheet(item: $store.pendingClose) { pending in ConfirmCloseDialog(pending: pending).themed(store) }
        .sheet(isPresented: $store.registerRepoOpen) { RegisterRepoSheet().themed(store) }
        .sheet(isPresented: $store.newItemOpen) { NewItemSheet().themed(store) }
        #if DEBUG
        .task { await DebugSnapshot.run(store: store) }
        #endif
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        @Bindable var store = store
        // Separate items without the macOS 26 shared Liquid Glass capsule: the controls draw their own chrome.
        ToolbarItem(placement: .primaryAction) {
            PillSegment(options: [
                PillOption(ViewMode.split, store.t("Split List"), icon: "list.bullet.rectangle"),
                PillOption(ViewMode.board, store.t("Board"), icon: "rectangle.split.3x1"),
            ], selection: $store.viewMode, fontSize: 12)
        }
        .withoutGlass()

        ToolbarItem(placement: .primaryAction) {
            Button { store.settingsOpen = true } label: { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(IconButtonStyle(bordered: true))
                .help(store.t("Devin CLI & Prompt Templates"))
        }
        .withoutGlass()

        ToolbarItem(placement: .primaryAction) {
            Button { withAnimation(.easeInOut(duration: 0.25)) { store.darkMode.toggle() } } label: {
                Image(systemName: store.darkMode ? "sun.max" : "moon")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(IconButtonStyle(bordered: true))
            .help(store.t("Toggle theme"))
        }
        .withoutGlass()
    }

    /// Slide-over detail sheet used by the Board view.
    @ViewBuilder
    private var boardSheetOverlay: some View {
        ZStack(alignment: .trailing) {
            if let id = store.sheetItemId, let item = store.item(id) {
                Color.black.opacity(store.darkMode ? 0.6 : 0.3)
                    .ignoresSafeArea()
                    .onTapGesture { store.sheetItemId = nil }
                    .transition(.opacity)

                DetailPane(item: item, onClose: { store.sheetItemId = nil })
                    .id(item.id)
                    .frame(maxWidth: 900)
                    .frame(maxHeight: .infinity)
                    // Shadow only the panel's backing shape: a .shadow on the whole pane is inherited by
                    // every child (cards, badges, buttons) and paints over the panel background.
                    .background {
                        Rectangle().fill(Palette.surface)
                            .shadow(color: .black.opacity(0.25), radius: 30, x: -6)
                    }
                    .overlay(alignment: .leading) { Rectangle().fill(Palette.border).frame(width: 1) }
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.92), value: store.sheetItemId)
    }
}

extension ToolbarContent {
    /// Hides the shared Liquid Glass background macOS 26 puts behind toolbar items; no-op on earlier systems.
    @ToolbarContentBuilder
    func withoutGlass() -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

extension View {
    /// Sheets get their own window; re-apply the app's theme & store.
    func themed(_ store: AppStore) -> some View {
        environment(store).preferredColorScheme(store.darkMode ? .dark : .light)
    }
}
