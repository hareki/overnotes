import Carbon.HIToolbox

/// Which key types which character on the current keyboard layout.
public struct KeyboardLayout {
    /// What a key types depends on whether Command is held: "Dvorak - QWERTY ⌘" then has the
    /// letters where QWERTY has them. Shortcuts with Command go by that.
    private let plain: [String: CGKeyCode], withCommand: [String: CGKeyCode]

    public static var current: KeyboardLayout {
        KeyboardLayout(of: TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue())
    }

    init(of source: TISInputSource) {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            plain = [:]
            withCommand = [:]
            return
        }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        (plain, withCommand) = data.withUnsafeBytes { bytes in
            let layout = bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            return (Self.keyCodes(in: layout, holding: 0), Self.keyCodes(in: layout, holding: cmdKey))
        }
    }

    /// - Parameter modifiers: the ones of the shortcut that the character is for.
    public func keyCode(for character: String, modifiers: Int) -> CGKeyCode? {
        keyCodes(modifiers)[character]
    }

    public func character(for keyCode: CGKeyCode, modifiers: Int) -> String? {
        keyCodes(modifiers).first { $0.value == keyCode }?.key
    }

    private func keyCodes(_ modifiers: Int) -> [String: CGKeyCode] { modifiers & cmdKey != 0 ? withCommand : plain }

    private static func keyCodes(
        in layout: UnsafePointer<UCKeyboardLayout>, holding modifiers: Int
    ) -> [String: CGKeyCode] {
        var keyCodes: [String: CGKeyCode] = [:]
        // Main keys only: the keypad repeats some of the same characters.
        for keyCode in CGKeyCode(0)..<CGKeyCode(kVK_ANSI_KeypadDecimal) {
            guard let character = character(for: keyCode, in: layout, holding: modifiers) else { continue }
            keyCodes[character] = keyCodes[character] ?? keyCode
        }
        return keyCodes
    }

    private static func character(
        for keyCode: CGKeyCode, in layout: UnsafePointer<UCKeyboardLayout>, holding modifiers: Int
    ) -> String? {
        var deadKeys: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDisplay), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, units.count, &length, &units)
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: units, count: length)
    }
}
