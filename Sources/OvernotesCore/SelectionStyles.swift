import Foundation

/// The styles that the toolbar shows as switched on.
public struct SelectionStyles: Equatable {
    /// Inline styles that all of the selected text has.
    public private(set) var inline: Set<NotesCommand> = []
    public private(set) var paragraph: NotesCommand?
    public private(set) var alignment = NotesCommand.alignLeft

    public init() {}

    /// - Parameter text: The selection as Accessibility describes it, or nil if Notes
    ///   fails to.
    public init(of text: NSAttributedString?) {
        let description = ParagraphDescription(of: text)
        paragraph = description.style
        alignment = description.alignment

        guard let text else { return }
        let runs = StyledRun.runs(in: text, inHeading: description.isHeading)
            .filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard !runs.isEmpty else { return }
        let styles: [(NotesCommand, (StyledRun) -> Bool)] = [
            (.bold, \.bold), (.italic, \.italic), (.underline, \.underline),
            (.strikethrough, \.strikethrough), (.addLink, { $0.link != nil }),
        ]
        inline = Set(styles.filter { runs.allSatisfy($0.1) }.map(\.0))
    }
}
