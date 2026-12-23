import AppKit
import SessionFeature
import SwiftUI

/// Confirms before quitting while Sessions are working, and ends every CLI (SESS-10).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var sessions: SessionModel?
    private var isTerminating = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let sessions, !isTerminating else { return .terminateNow }
        guard confirmQuitting() else { return .terminateCancel }
        isTerminating = true
        guard !sessions.liveSessions.isEmpty || !sessions.launching.isEmpty else { return .terminateNow }
        Task {
            await sessions.endAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Returns true if nothing would be interrupted or the user agrees.
    private func confirmQuitting() -> Bool {
        guard let sessions, sessions.hasUnfinishedWork else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = sessions.translate("Quit Ferv and end its sessions?")
        alert.informativeText = sessions.translate(
            "{{count}} sessions are still active. You can resume their conversations the next time you open Ferv.",
            ["count": max(sessions.liveSessions.count, 1)]
        )
        alert.addButton(withTitle: sessions.translate("End sessions and quit"))
        alert.addButton(withTitle: sessions.translate("Cancel")).keyEquivalent = "\u{1B}"
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// Routes closing the window through quitting. Otherwise the window would be gone before the user could cancel.
struct QuitOnClose: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowFinder(coordinator: context.coordinator) }
    func updateNSView(_ view: NSView, context: Context) {}
    func makeCoordinator() -> CloseGuard { CloseGuard() }

    private final class WindowFinder: NSView {
        let coordinator: CloseGuard

        init(coordinator: CloseGuard) {
            self.coordinator = coordinator
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            guard let window, window.delegate !== coordinator else { return }
            coordinator.original = window.delegate
            window.delegate = coordinator
        }
    }

    /// Handles closing and passes everything else on to SwiftUI's own window delegate.
    final class CloseGuard: NSObject, NSWindowDelegate {
        nonisolated(unsafe) weak var original: (any NSWindowDelegate)?

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            NSApp.terminate(nil)
            return false
        }

        nonisolated override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }

        nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
    }
}
