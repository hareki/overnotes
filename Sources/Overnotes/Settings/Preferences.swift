import Carbon.HIToolbox
import Foundation
import Observation
import OvernotesCore

/// What the user can change in Settings. Kept in the user defaults and observable,
/// so features can follow a change right away.
@MainActor @Observable
final class Preferences {
    static let defaultQuickOpenShortcut = Shortcut(keyCode: kVK_ANSI_O, modifiers: cmdKey)!
    private static let defaults = UserDefaults.standard

    var quickOpenShortcut = defaults.data(forKey: "quickOpenShortcut")
        .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? defaultQuickOpenShortcut {
        didSet { Self.defaults.set(try? JSONEncoder().encode(quickOpenShortcut), forKey: "quickOpenShortcut") }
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
}
