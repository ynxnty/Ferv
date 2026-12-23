import AppKit
import SwiftTerm
import SwiftUI

/// The terminal emulator of one Session. It keeps receiving output while it is not on screen.
@MainActor
final class TerminalScreen {
    let view: TerminalView
    private let delegate = Delegate()

    var onInput: ((Data) -> Void)? {
        get { delegate.onInput }
        set { delegate.onInput = newValue }
    }
    var onResize: ((_ columns: Int, _ rows: Int) -> Void)? {
        get { delegate.onResize }
        set { delegate.onResize = newValue }
    }

    init() {
        view = TerminalView(frame: CGRect(x: 0, y: 0, width: 900, height: 560))
        view.terminalDelegate = delegate
        // The agent's state signals are read separately. Without a handler, each one is logged as unknown.
        view.getTerminal().registerOscHandler(code: 7501) { _ in }
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.nativeBackgroundColor = NSColor(srgbRed: 0x09 / 255, green: 0x09 / 255, blue: 0x0B / 255, alpha: 1)
        view.nativeForegroundColor = NSColor(srgbRed: 0xD4 / 255, green: 0xD4 / 255, blue: 0xD8 / 255, alpha: 1)
    }

    var columns: Int { view.getTerminal().cols }
    var rows: Int { view.getTerminal().rows }

    func show(_ output: Data) {
        view.feed(byteArray: ArraySlice(output))
    }

    /// The text on screen, for tests.
    var text: String { String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self) }

    @MainActor
    private final class Delegate: @preconcurrency TerminalViewDelegate {
        var onInput: ((Data) -> Void)?
        var onResize: ((Int, Int) -> Void)?

        func send(source: TerminalView, data: ArraySlice<UInt8>) { onInput?(Data(data)) }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { onResize?(newCols, newRows) }

        /// The output can contain links from issues and web pages, so only web addresses are opened.
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
            NSWorkspace.shared.open(url)
        }

        /// Output must not be able to replace the user's clipboard.
        func clipboardCopy(source: TerminalView, content: Data) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        func bell(source: TerminalView) {}
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    }
}

/// Places the Session's one terminal view into the current view hierarchy.
struct TerminalScreenView: NSViewRepresentable {
    let screen: TerminalScreen

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        guard screen.view.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        screen.view.frame = container.bounds
        screen.view.autoresizingMask = [.width, .height]
        container.addSubview(screen.view)
        DispatchQueue.main.async { [view = screen.view] in view.window?.makeFirstResponder(view) }
    }
}

/// Answers that the emulator gives on its own, such as the cursor position. They are not typed by the user.
enum TerminalReport {
    static func isReport(_ input: Data) -> Bool {
        let text = String(decoding: input, as: UTF8.self)
        guard text.hasPrefix("\u{1B}") else { return false }
        // Focus in and out, cursor position, device attributes and status, mode reports, window size, OSC, and DCS replies.
        return text.wholeMatch(of: /(\x1B\[[IO]|\x1B\[\??\d+;\d+(;\d+)?R|\x1B\[[?>=]?[\d;]*[cnt]|\x1B\[\??[\d;]+\$y|\x1B\[\?\d+u|\x1B[\]P].*)+/
            .dotMatchesNewlines()) != nil
    }
}
