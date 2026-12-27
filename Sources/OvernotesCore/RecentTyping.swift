/// The text typed in the last moments, which Notes may not have taken in yet.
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
    ///   - typed: what the key press types, or nil for keys that edit or move. Input
    ///     tools such as OpenKey send several characters at once.
    ///   - time: when the key was pressed, on any steady clock.
    public mutating func record(_ typed: String?, at time: Duration) {
        if hasSettled(at: time) { text = "" }
        lastKeyPress = time
        if let typed, typed.allSatisfy(\.isTextual) {
            text = String((text + typed).suffix(Self.maximumLength))
        } else {
            text = ""
        }
    }

    /// The character before the caret, or nil when typing alone does not tell.
    public func lastCharacter(at time: Duration) -> Character? {
        hasSettled(at: time) ? nil : text.last
    }

    public func isReflected(in line: String, at time: Duration) -> Bool {
        hasSettled(at: time) || (!text.isEmpty && line.hasSuffix(text))
    }

    private func hasSettled(at time: Duration) -> Bool {
        time - lastKeyPress > Self.settlingTime
    }
}

extension Character {
    fileprivate var isTextual: Bool {
        self == " " || isLetter || isNumber || isPunctuation || isSymbol
    }
}
