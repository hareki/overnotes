import Carbon.HIToolbox

/// Which key types which character on the current keyboard layout.
struct KeyboardLayout {
    private let keyCodes: [String: CGKeyCode]

    static var current: KeyboardLayout {
        let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return KeyboardLayout(keyCodes: [:])
        }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            let layout = bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            var keyCodes: [String: CGKeyCode] = [:]
            // Main keys only: the keypad repeats some of the same characters.
            for keyCode in CGKeyCode(0)..<CGKeyCode(kVK_ANSI_KeypadDecimal) {
                guard let character = character(for: keyCode, in: layout) else { continue }
                keyCodes[character] = keyCodes[character] ?? keyCode
            }
            return KeyboardLayout(keyCodes: keyCodes)
        }
    }

    func keyCode(for character: String) -> CGKeyCode? { keyCodes[character] }

    func character(for keyCode: CGKeyCode) -> String? {
        keyCodes.first { $0.value == keyCode }?.key
    }

    private static func character(
        for keyCode: CGKeyCode, in layout: UnsafePointer<UCKeyboardLayout>
    ) -> String? {
        var deadKeys: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, units.count, &length, &units)
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: units, count: length)
    }
}
