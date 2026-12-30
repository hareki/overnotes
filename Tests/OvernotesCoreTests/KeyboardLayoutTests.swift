import Carbon.HIToolbox
import Testing
@testable import OvernotesCore

@MainActor @Suite struct KeyboardLayouts {
    private func layout(_ name: String) throws -> KeyboardLayout {
        let wanted = [kTISPropertyInputSourceID: "com.apple.keylayout.\(name)"] as CFDictionary
        let sources = TISCreateInputSourceList(wanted, true).takeRetainedValue() as? [TISInputSource]
        return KeyboardLayout(of: try #require(sources?.first))
    }

    @Test(arguments: [
        ("US", kVK_ANSI_B, kVK_ANSI_B), ("Dvorak", kVK_ANSI_N, kVK_ANSI_N), ("DVORAK-QWERTYCMD", kVK_ANSI_N, kVK_ANSI_B),
    ])
    func findsTheKeyThatTypesB(name: String, plain: Int, withCommand: Int) throws {
        let layout = try layout(name)
        #expect(layout.keyCode(for: "b", modifiers: controlKey) == CGKeyCode(plain))
        #expect(layout.keyCode(for: "b", modifiers: cmdKey | shiftKey) == CGKeyCode(withCommand))
        #expect(layout.character(for: CGKeyCode(withCommand), modifiers: cmdKey) == "b")
        #expect(layout.character(for: CGKeyCode(plain), modifiers: 0) == "b")
    }
}
