import ApplicationServices
import OvernotesCore

/// Finds commands in Notes' menu bar and runs them without opening a menu.
@MainActor
final class NotesMenu {
    private let application: AXUIElement
    private var items: [NotesCommand: AXUIElement] = [:]

    init(application: AXUIElement) {
        self.application = application
    }

    /// Notes ignores the command when it does not apply, just as if its menu item
    /// were clicked while dimmed.
    func perform(_ command: NotesCommand) {
        if let item = items[command], item.press() { return }
        items[command] = find(command)
        items[command]?.press()
    }

    /// The shortcuts as they are set in Notes, including ones changed in System
    /// Settings.
    func shortcuts() -> [NotesCommand: KeyEquivalent] {
        let layout = KeyboardLayout.current
        var shortcuts: [NotesCommand: KeyEquivalent] = [:]
        for command in NotesCommand.allCases {
            guard let item = find(command) else { continue }
            items[command] = item
            shortcuts[command] = KeyEquivalent(menuItem: item, layout: layout)
        }
        return shortcuts
    }

    private func find(_ command: NotesCommand) -> AXUIElement? {
        guard let menuBar: AXUIElement = application.value(kAXMenuBarAttribute) else { return nil }
        return command.menuPath.reduce(menuBar as AXUIElement?) { parent, title in
            guard let parent else { return nil }
            let entries = parent.children.flatMap { $0.role == kAXMenuRole ? $0.children : [$0] }
            return entries.first { $0.value(kAXTitleAttribute) == title }
        }
    }
}

struct KeyEquivalent: Sendable {
    var keyCode: CGKeyCode
    var flags: CGEventFlags

    init?(menuItem: AXUIElement, layout: KeyboardLayout) {
        guard let character: String = menuItem.value(kAXMenuItemCmdCharAttribute),
              let keyCode = layout.keyCode(for: character.lowercased())
        else { return nil }
        let modifiers = AXMenuItemModifiers(rawValue: menuItem.value(kAXMenuItemCmdModifiersAttribute) ?? 0)
        self.keyCode = keyCode
        flags = modifiers.contains(.noCommand) ? [] : .maskCommand
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
    }
}

extension NotesCommand {
    fileprivate var menuPath: [String] {
        switch self {
        case .title: ["Format", "Title"]
        case .heading: ["Format", "Heading"]
        case .subheading: ["Format", "Subheading"]
        case .body: ["Format", "Body"]
        case .monostyled: ["Format", "Monostyled"]
        case .bulletedList: ["Format", "Bulleted List"]
        case .dashedList: ["Format", "Dashed List"]
        case .numberedList: ["Format", "Numbered List"]
        case .blockQuote: ["Format", "Block Quote"]
        case .checklist: ["Format", "Checklist"]
        case .bold: ["Format", "Font", "Bold"]
        case .italic: ["Format", "Font", "Italic"]
        case .underline: ["Format", "Font", "Underline"]
        case .strikethrough: ["Format", "Font", "Strikethrough"]
        case .highlight: ["Format", "Font", "Highlight"]
        case .addLink: ["Edit", "Add Link…"]
        case .alignLeft: ["Format", "Alignment", "Align Left"]
        case .alignCenter: ["Format", "Alignment", "Center"]
        case .justify: ["Format", "Alignment", "Justify"]
        case .alignRight: ["Format", "Alignment", "Align Right"]
        case .paste: ["Edit", "Paste"]
        case .showWritingTools: ["Edit", "Writing Tools", "Show Writing Tools"]
        }
    }
}
