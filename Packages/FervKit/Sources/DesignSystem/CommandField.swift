import AppKit
import SwiftUI

/// A text field that reports arrow keys, Return, and Escape while keeping the focus.
///
/// It uses the text system's commands rather than key events. While an input method converts text, for example
/// Japanese, those keys belong to the input method and are not reported.
public struct CommandField: NSViewRepresentable {
    public enum Command { case up, down, submit, cancel }

    @Binding var text: String
    let placeholder: String
    let onCommand: (Command) -> Void

    public init(text: Binding<String>, placeholder: String, onCommand: @escaping (Command) -> Void) {
        _text = text
        self.placeholder = placeholder
        self.onCommand = onCommand
    }

    public func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.delegate = context.coordinator
        field.lineBreakMode = .byTruncatingTail
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    public func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = placeholder
    }

    public func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// Takes the focus as soon as it appears.
    private final class FocusingTextField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommandField

        init(parent: CommandField) { self.parent = parent }

        public func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { parent.text = field.stringValue }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let commands: [Selector: Command] = [
                #selector(NSResponder.moveUp(_:)): .up,
                #selector(NSResponder.moveDown(_:)): .down,
                #selector(NSResponder.insertNewline(_:)): .submit,
                #selector(NSResponder.cancelOperation(_:)): .cancel,
            ]
            guard let command = commands[selector] else { return false }
            parent.onCommand(command)
            return true
        }
    }
}
