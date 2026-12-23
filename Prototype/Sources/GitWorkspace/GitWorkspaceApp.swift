import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched via `swift run` (no .app bundle / Info.plist).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct GitWorkspaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup("Git Workspace") {
            RootView()
                .environment(store)
                .preferredColorScheme(store.darkMode ? .dark : .light)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(store.t("Devin CLI & Prompt Templates") + "…") { store.settingsOpen = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu(store.t("Go")) {
                Button(store.t("Jump to Pull Request, Issue, Repository, or View...")) {
                    withAnimation(.easeOut(duration: 0.18)) { store.cmdOpen.toggle() }
                }
                .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button(store.t("Split List")) { withAnimation { store.viewMode = .split } }
                    .keyboardShortcut("1", modifiers: .command)
                Button(store.t("Board")) { withAnimation { store.viewMode = .board } }
                    .keyboardShortcut("2", modifiers: .command)
                Divider()
                Button(store.t("Toggle theme")) { store.darkMode.toggle() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }
    }
}
