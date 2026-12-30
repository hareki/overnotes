import AppKit
import SwiftUI

/// The search field, which has the keyboard from the moment it shows.
///
/// It is not a SwiftUI `TextField` because that one reports text only after an
/// input method finished the word, and never reports the up and down commands.
struct SearchField: NSViewRepresentable {
    enum Command { case up, down, open, close }

    let prompt: String
    @Binding var text: String
    let perform: (Command) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusedTextField()
        field.stringValue = text
        field.placeholderString = prompt
        field.font = .systemFont(ofSize: 20)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = context.coordinator
        // AutoFill keeps the last field it saw alive, so the field must not hold on
        // to anything in turn.
        field.onEdit = { [weak coordinator = context.coordinator] in coordinator?.field.text = $0 }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {}

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let field: SearchField

        init(_ field: SearchField) { self.field = field }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp): field.perform(.up)
            case #selector(NSResponder.moveDown): field.perform(.down)
            case #selector(NSResponder.insertNewline): field.perform(.open)
            case #selector(NSResponder.cancelOperation): field.perform(.close)
            // Nothing else in the panel takes typing.
            case #selector(NSResponder.insertTab), #selector(NSResponder.insertBacktab): break
            default: return false
            }
            return true
        }
    }
}

private final class FocusedTextField: NSTextField {
    var onEdit: (String) -> Void = { _ in }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder(), let editor = currentEditor() as? NSTextView else { return false }
        // Unlike the field's own notifications, this one includes unfinished words.
        NotificationCenter.default.addObserver(
            self, selector: #selector(edited), name: NSTextStorage.didProcessEditingNotification,
            object: editor.textStorage)
        return true
    }

    /// These shortcuts come from the Edit menu in other apps. Overnotes has no menu bar.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let edit: Selector? = switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
        case ("a", .command): #selector(NSText.selectAll)
        case ("x", .command): #selector(NSText.cut)
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste)
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        guard let edit, let editor = currentEditor() else { return super.performKeyEquivalent(with: event) }
        return editor.tryToPerform(edit, with: self)
    }

    @objc private func edited(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage.editedMask.contains(.editedCharacters) else { return }
        onEdit(storage.string)
    }
}
