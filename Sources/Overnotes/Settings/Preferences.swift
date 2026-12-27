import Carbon.HIToolbox
import Foundation
import Observation
import OvernotesCore

/// What the user can change in Settings. Kept in the user defaults and observable,
/// so features can follow a change right away.
@MainActor @Observable
final class Preferences {
    static let defaultQuickOpenShortcut = Shortcut(keyCode: kVK_ANSI_O, modifiers: cmdKey)!

    var quickOpenShortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(quickOpenShortcut), forKey: "quickOpenShortcut") }
    }
    var formatsMarkdown: Bool {
        didSet { defaults.set(formatsMarkdown, forKey: "formatsMarkdown") }
    }
    var showsSelectionToolbar: Bool {
        didSet { defaults.set(showsSelectionToolbar, forKey: "showsSelectionToolbar") }
    }

    var showsAnimations: Bool {
        didSet { defaults.set(showsAnimations, forKey: "showsAnimations") }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        quickOpenShortcut = defaults.data(forKey: "quickOpenShortcut")
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? Self.defaultQuickOpenShortcut
        formatsMarkdown = defaults.object(forKey: "formatsMarkdown") as? Bool ?? true
        showsSelectionToolbar = defaults.object(forKey: "showsSelectionToolbar") as? Bool ?? true
        showsAnimations = defaults.object(forKey: "showsAnimations") as? Bool ?? true
    }
}
