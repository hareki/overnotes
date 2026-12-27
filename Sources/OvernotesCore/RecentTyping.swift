/// The characters typed in the last moments, which Notes may not have taken in yet.
///
/// Reading a note while keys are still on their way gives an outdated line. The
/// line is current once it ends with everything typed just now.
public struct RecentTyping: Sendable {
    private static let settlingTime: Duration = .milliseconds(200)
    private static let maximumLength = 32

    private var text = ""
    private var lastKeyPress: Duration = .zero

    public init() {}

    /// - Parameters:
    ///   - character: what the key types, or nil for keys that edit or move.
    ///   - time: when the key was pressed, on any steady clock.
    public mutating func record(_ character: Character?, at time: Duration) {
        if time - lastKeyPress > Self.settlingTime { text = "" }
        lastKeyPress = time
        if let character, character.isTextual {
            text = String((text + String(character)).suffix(Self.maximumLength))
        } else {
            text = ""
        }
    }

    public func isReflected(in line: String, at time: Duration) -> Bool {
        time - lastKeyPress > Self.settlingTime || line.hasSuffix(text)
    }
}

extension Character {
    fileprivate var isTextual: Bool {
        self == " " || isLetter || isNumber || isPunctuation || isSymbol
    }
}
