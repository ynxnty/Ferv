#if DEBUG
import SwiftUI
import AppKit

/// Debug-only: `GW_SNAPSHOT_DIR=/path swift run` walks through key screens, writes PNGs of the app's own
/// windows (no Screen Recording permission needed), then quits.
@MainActor
enum DebugSnapshot {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["GW_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    }

    static func run(store: AppStore) async {
        guard let dir = directory else { return }
        current = store
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        func step(_ name: String, wait: Double = 0.9, _ change: () -> Void) async {
            change()
            try? await Task.sleep(for: .seconds(wait))
            capture(name, to: dir)
        }

        try? await Task.sleep(for: .seconds(1.5))
        if let mode = ProcessInfo.processInfo.environment["GW_LAYOUT_LOG"] {
            if mode == "board" { store.viewMode = .board }
            if mode == "empty" { store.listQuery = "zzzz" }
            if mode == "session" { store.detailTab = .session }
            try? await Task.sleep(for: .seconds(1))
            for w in NSApp.windows where w.isVisible {
                print("window", w.frame, "content", w.contentView?.frame ?? .zero,
                      "layoutRect", w.contentLayoutRect, "fitting", w.contentView?.fittingSize ?? .zero,
                      "screen", w.screen?.visibleFrame ?? .zero)
                func dump(_ v: NSView, _ d: Int) {
                    guard d < 7 else { return }
                    if d < 2 { print(String(repeating: "  ", count: d), String(describing: type(of: v)).prefix(60), v.frame) }
                    v.subviews.forEach { dump($0, d + 1) }
                }
                if let c = w.contentView { dump(c, 0) }
            }
            NSApp.terminate(nil)
        }
        await step("01-split-issue") {}
        await step("02-split-pr") { store.activeWorkType = .pr; store.selectedItemId = 412 }
        await step("03-session-draft") { store.openDraft(412) }
        await step("04-session-terminal", wait: 1.5) { store.runDraft(412) }
        await step("05-board") { store.viewMode = .board }
        await step("06-board-sheet") { store.sheetItemId = 411; store.detailTab = .overview }
        await step("07-dark-board") { store.sheetItemId = nil; store.darkMode = true }
        await step("08-dark-split-files") { store.viewMode = .split; store.selectedItemId = 412; store.detailTab = .files }
        await step("09-settings-ja", wait: 1.4) { store.setLanguage(.ja); store.settingsOpen = true }
        await step("10-confirm-merge") { store.settingsOpen = false; store.updateState(412, .merged) }
        await step("11-palette") { store.pendingClose = nil; store.darkMode = false; store.cmdOpen = true }
        NSApp.terminate(nil)
    }

    private static func capture(_ name: String, to dir: URL) {
        guard let store = current else { return }
        let content = ZStack {
            if store.viewMode == .split { SplitListView() } else { BoardView() }
        }
        .overlay { if let id = store.sheetItemId, let item = store.item(id) {
            HStack { Spacer(); DetailPane(item: item, onClose: {}).frame(width: 900).background(Palette.surface) }
        } }
        .overlay { if store.cmdOpen { CommandPalette() } }
        .frame(width: 1200, height: 800)
        .background(Palette.appBackground)
        .environment(store)
        .environment(\.colorScheme, store.darkMode ? .dark : .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        if let img = renderer.nsImage, let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }
    static var current: AppStore?
}
#endif
