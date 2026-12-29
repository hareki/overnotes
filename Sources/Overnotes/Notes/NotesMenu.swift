import ApplicationServices
import Carbon.HIToolbox
import OvernotesAccessibility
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
        if let item = items[command], run(item) { return }
        items[command] = item(for: command)
        _ = items[command].map(run)
    }

    /// Prefers the item's shortcut, because Notes then brings the item up to date
    /// first. Without that, Bold and Italic only ever add their style.
    private func run(_ item: AXUIElement) -> Bool {
        guard let shortcut = Shortcut(of: item, on: .current) else { return item.press() }
        shortcut.keyPress()?.postToPid(application.pid)
        return true
    }

    /// The shortcuts as they are set in Notes, including ones changed in System
    /// Settings.
    /// Empty when Notes does not answer.
    func shortcuts() -> [NotesCommand: Shortcut] {
        let layout = KeyboardLayout.current
        items = find(NotesCommand.allCases)
        // One menu that did not answer would leave out all of its commands.
        guard [.paste, .body, .bold].allSatisfy({ items[$0] != nil }) else { return [:] }
        return items.compactMapValues { Shortcut(of: $0, on: layout) }
    }

    /// The titles of the commands that have one of `shortcuts` in Notes. One in a submenu
    /// comes with the title of that, such as "Indentation > Increase".
    func titles(ofCommandsWith shortcuts: Set<Shortcut>) -> [Shortcut: String] {
        let layout = KeyboardLayout.current
        var titles: [Shortcut: String] = [:]
        func search(_ parent: AXUIElement, path: [String]) {
            for item in Self.items(of: parent) where titles.count < shortcuts.count {
                let path = path + [item.value(kAXTitleAttribute) ?? ""]
                if let shortcut = Shortcut(of: item, on: layout), shortcuts.contains(shortcut), titles[shortcut] == nil {
                    titles[shortcut] = path.dropFirst().joined(separator: " > ")
                }
                search(item, path: path)
            }
        }
        if let menuBar { search(menuBar, path: []) }
        return titles
    }

    /// The order from Notes' settings, for folders that have none of their own. Nil when
    /// Notes does not answer.
    var defaultNoteOrder: NoteOrder? {
        let sortMenu = menuBar.flatMap { Self.entries(of: $0)["View"] }.flatMap { Self.entries(of: $0)["Sort By"] }
        return sortMenu.map(Self.entries)?.keys.compactMap(NoteOrder.init(defaultMenuItem:)).first
    }

    /// An element of its own, so that a timeout set on it stays out of `perform`.
    func item(for command: NotesCommand) -> AXUIElement? { find([command])[command] }

    /// The title in the menu bar, above the commands that style text.
    var formatMenu: AXUIElement? { menuBar.flatMap { Self.entries(of: $0)["Format"] } }

    private var menuBar: AXUIElement? { application.value(kAXMenuBarAttribute) }

    /// Lists every menu only once, because each title is a question to Notes.
    private func find(_ commands: [NotesCommand]) -> [NotesCommand: AXUIElement] {
        var menus: [[String]: [String: AXUIElement]] = [:]
        func item(at path: [String]) -> AXUIElement? {
            guard let title = path.last else { return menuBar }
            let parent = Array(path.dropLast())
            let entries = menus[parent] ?? item(at: parent).map(Self.entries) ?? [:]
            menus[parent] = entries
            return entries[title]
        }
        return commands.reduce(into: [:]) { $0[$1] = item(at: $1.menuPath) }
    }

    private static func items(of parent: AXUIElement) -> [AXUIElement] {
        parent.children.flatMap { $0.role == kAXMenuRole ? $0.children : [$0] }
    }

    private static func entries(of parent: AXUIElement) -> [String: AXUIElement] {
        Dictionary(items(of: parent).compactMap { entry in
            entry.value(kAXTitleAttribute, as: String.self).map { ($0, entry) }
        }) { first, _ in first }
    }
}

extension Shortcut {
    fileprivate init?(of menuItem: AXUIElement, on layout: KeyboardLayout) {
        guard let character: String = menuItem.value(kAXMenuItemCmdCharAttribute),
              let keyCode = layout.keyCode(for: character.lowercased())
        else { return nil }
        let modifiers = AXMenuItemModifiers(rawValue: menuItem.value(kAXMenuItemCmdModifiersAttribute) ?? 0)
        var mask = modifiers.contains(.noCommand) ? 0 : cmdKey
        if modifiers.contains(.shift) { mask |= shiftKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.control) { mask |= controlKey }
        self.init(keyCode: Int(keyCode), modifiers: mask)
    }
}

extension NotesCommand {
    /// What the menu item says, without the dots that announce a dialog.
    var name: String { menuPath.last!.replacing("…", with: "") }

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
        case .paste: ["Edit", "Paste"]
        case .showWritingTools: ["Edit", "Writing Tools", "Show Writing Tools"]
        }
    }
}
