import Carbon.HIToolbox
import Foundation
import Testing
@testable import OvernotesCore

@Suite struct Shortcuts {
    @Test func needsMoreThanShift() {
        #expect(Shortcut(keyCode: kVK_ANSI_O, modifiers: 0) == nil)
        #expect(Shortcut(keyCode: kVK_ANSI_O, modifiers: shiftKey) == nil)
        #expect(Shortcut(keyCode: kVK_ANSI_O, modifiers: optionKey) != nil)
    }

    @Test func writesModifiersInMenuOrder() {
        let shortcut = Shortcut(keyCode: kVK_ANSI_O, modifiers: cmdKey | shiftKey | optionKey | controlKey)
        #expect(shortcut?.title(typing: "o") == "⌃⌥⇧⌘O")
    }

    @Test func namesKeysThatTypeNothingVisible() {
        #expect(Shortcut(keyCode: kVK_Space, modifiers: cmdKey)?.title(typing: " ") == "⌘Space")
        #expect(Shortcut(keyCode: kVK_F5, modifiers: cmdKey)?.title(typing: nil) == "⌘F5")
        #expect(Shortcut(keyCode: kVK_ANSI_Keypad1, modifiers: cmdKey)?.title(typing: nil) == "⌘Key 83")
    }

    @Test func survivesCoding() throws {
        let shortcut = try #require(Shortcut(keyCode: kVK_ANSI_K, modifiers: cmdKey | shiftKey))
        #expect(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(shortcut)) == shortcut)
    }
}
