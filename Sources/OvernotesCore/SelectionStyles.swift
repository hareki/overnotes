import Foundation

/// The styles that the toolbar shows as switched on.
public struct SelectionStyles: Equatable {
    /// Inline styles that all of the selected text has.
    public private(set) var inline: Set<NotesCommand> = []
    /// Block quotes have another style in them.
    public private(set) var paragraph: Set<NotesCommand> = []

    public init() {}

    /// - Parameter text: The selection as Notes describes it.
    public init(of text: StyledText) {
        paragraph = Set([text.paragraph, text.isQuoted ? .blockQuote : nil].compactMap(\.self))

        let runs = text.runs.filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard !runs.isEmpty else { return }
        let styles: [(NotesCommand, (StyledRun) -> Bool)] = [
            (.bold, \.bold), (.italic, \.italic), (.underline, \.underline),
            (.strikethrough, \.strikethrough), (.highlight, { $0.highlight != nil }), (.addLink, { $0.link != nil }),
        ]
        inline = Set(styles.filter { runs.allSatisfy($0.1) }.map(\.0))
    }
}
