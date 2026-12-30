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
        items = findAll()
        // One menu that did not answer would leave out all of its commands.
        guard [.paste, .body, .bold].allSatisfy({ items[$0] != nil }) else { return [:] }
        return items.compactMapValues { Shortcut(of: $0, on: layout) }
    }

    /// The titles of the commands that have one of `shortcuts` in Notes. One in a submenu
    /// comes with the title of that, such as "Indentation > Increase".
    func titles(ofCommandsWith shortcuts: Set<Shortcut>) -> [Shortcut: String] {
        let layout = KeyboardLayout.current
        var titles: [Shortcut: String] = [:]
        func search(_ parent: AXUIElement, path: [AXUIElement]) {
            for item in parent.menuItems where titles.count < shortcuts.count {
                let path = path + [item]
                if let shortcut = Shortcut(of: item, on: layout), shortcuts.contains(shortcut), titles[shortcut] == nil {
                    titles[shortcut] = path.dropFirst().map { $0.title ?? "" }.joined(separator: " > ")
                }
                search(item, path: path)
            }
        }
        if let menuBar = application.menuBar { search(menuBar, path: []) }
        return titles
    }

    /// Whether Notes shows the English titles that commands are found by. Nil when it does not
    /// answer.
    var isInEnglish: Bool? {
        let menus = application.menuBar?.menuItems ?? [], titles = menus.compactMap(\.title)
        guard !menus.isEmpty, titles.count == menus.count else { return nil }
        // Some other languages have one of them as well, such as "Format".
        return Set(["Edit", "Format", "View"]).isSubset(of: titles)
    }

    /// The order from Notes' settings, for folders that have none of their own. Nil when
    /// Notes does not answer.
    var defaultNoteOrder: NoteOrder? {
        application.menuItem(at: ["View", "Sort By"])?.menuItems
            .compactMap { $0.title.flatMap(NoteOrder.init(defaultMenuItem:)) }.first
    }

    /// An element of its own, so that a timeout set on it stays out of `perform`.
    func item(for command: NotesCommand) -> AXUIElement? { application.menuItem(at: command.menuPath) }

    /// The title in the menu bar, above the commands that style text.
    var formatMenu: AXUIElement? { application.menuItem(at: ["Format"]) }

    /// Lists every menu only once, because each title is a question to Notes.
    private func findAll() -> [NotesCommand: AXUIElement] {
        var menus: [[String]: [String: AXUIElement]] = [:]
        func item(at path: [String]) -> AXUIElement? {
            guard let title = path.last else { return application.menuBar }
            let parent = Array(path.dropLast())
            let entries = menus[parent] ?? item(at: parent).map(Self.entries) ?? [:]
            menus[parent] = entries
            return entries[title]
        }
        return NotesCommand.allCases.reduce(into: [:]) { $0[$1] = item(at: $1.menuPath) }
    }

    private static func entries(of parent: AXUIElement) -> [String: AXUIElement] {
        Dictionary(parent.menuItems.compactMap { entry in entry.title.map { ($0, entry) } }) { first, _ in first }
    }
}

extension Shortcut {
    fileprivate init?(of menuItem: AXUIElement, on layout: KeyboardLayout) {
        guard let character: String = menuItem.value(kAXMenuItemCmdCharAttribute) else { return nil }
        let modifiers = AXMenuItemModifiers(rawValue: menuItem.value(kAXMenuItemCmdModifiersAttribute) ?? 0)
        var mask = modifiers.contains(.noCommand) ? 0 : cmdKey
        if modifiers.contains(.shift) { mask |= shiftKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.control) { mask |= controlKey }
        guard let keyCode = layout.keyCode(for: character.lowercased(), modifiers: mask) else { return nil }
        self.init(keyCode: Int(keyCode), modifiers: mask)
    }
}

extension NotesCommand {
    /// What the menu item says, without the dots that announce a dialog.
    var name: String { menuPath.last!.replacing("…", with: "") }
}
