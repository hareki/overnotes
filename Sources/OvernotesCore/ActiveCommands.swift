extension StyledText {
    /// The commands that the toolbar shows as switched on: the style of the paragraph, and the
    /// inline styles that all of the text has. Block quotes have another style in them.
    public var activeCommands: Set<NotesCommand> {
        let paragraph = [paragraph?.command, isQuoted ? .blockQuote : nil].compactMap(\.self)
        let runs = runs.filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard !runs.isEmpty else { return Set(paragraph) }
        let styles: [(NotesCommand, (StyledRun) -> Bool)] = [
            (.bold, \.bold), (.italic, \.italic), (.underline, \.underline),
            (.strikethrough, \.strikethrough), (.highlight, { $0.highlight != nil }), (.addLink, { $0.link != nil }),
        ]
        return Set(paragraph + styles.filter { runs.allSatisfy($0.1) }.map(\.0))
    }
}

extension NoteBody.Paragraph.Style {
    /// The command that sets it.
    package var command: NotesCommand {
        switch self {
        case .title: .title
        case .heading: .heading
        case .subheading: .subheading
        case .body: .body
        case .monostyled: .monostyled
        case .bulleted: .bulletedList
        case .dashed: .dashedList
        case .numbered: .numberedList
        case .checklist: .checklist
        }
    }
}
