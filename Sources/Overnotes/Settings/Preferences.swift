import Foundation
import Observation
import OvernotesCore

/// What the user can change in Settings. Kept in the user defaults and observable,
/// so features can follow a change right away.
@MainActor @Observable
final class Preferences {
    private static let defaults = UserDefaults.standard

    var shortcuts: [ShortcutAction: Shortcut] = ShortcutAction.allCases.reduce(into: [:]) { shortcuts, action in
        shortcuts[action] = defaults.data(forKey: key(for: action))
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    } {
        didSet {
            for action in ShortcutAction.allCases where shortcuts[action] != oldValue[action] {
                let data = shortcuts[action].flatMap { try? JSONEncoder().encode($0) }
                Self.defaults.set(data, forKey: Self.key(for: action))
            }
        }
    }
    var formatsMarkdown = defaults.object(forKey: "formatsMarkdown") as? Bool ?? true {
        didSet { Self.defaults.set(formatsMarkdown, forKey: "formatsMarkdown") }
    }
    var showsSelectionToolbar = defaults.object(forKey: "showsSelectionToolbar") as? Bool ?? true {
        didSet { Self.defaults.set(showsSelectionToolbar, forKey: "showsSelectionToolbar") }
    }
    var showsAnimations = defaults.object(forKey: "showsAnimations") as? Bool ?? true {
        didSet { Self.defaults.set(showsAnimations, forKey: "showsAnimations") }
    }

    private static func key(for action: ShortcutAction) -> String { "\(action.rawValue)Shortcut" }
}
