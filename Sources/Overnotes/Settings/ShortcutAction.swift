import OvernotesCore

/// What a shortcut of Overnotes does. None has a shortcut until the user sets one.
enum ShortcutAction: String, CaseIterable {
    case quickOpen, previousNote, nextNote

    var name: String {
        switch self {
        case .quickOpen: "Quick Open"
        case .previousNote: "Previous note"
        case .nextNote: "Next note"
        }
    }

    var purpose: String {
        switch self {
        case .quickOpen: "Finds a note or folder and jumps to it."
        case .previousNote: "Opens the note above in the list."
        case .nextNote: "Opens the note below in the list."
        }
    }
}

extension [ShortcutAction: Shortcut] {
    /// Another action with the same shortcut.
    func rival(of action: ShortcutAction) -> ShortcutAction? {
        guard let shortcut = self[action] else { return nil }
        return ShortcutAction.allCases.first { $0 != action && self[$0] == shortcut }
    }
}
