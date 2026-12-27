/// A command in Notes' menu bar. Paragraph styles and alignments go by the name of
/// the command that sets them.
public enum NotesCommand: CaseIterable, Sendable {
    case title, heading, subheading, body, monostyled
    case bulletedList, dashedList, numberedList, blockQuote, checklist
    case bold, italic, underline, strikethrough, highlight, addLink
    case alignLeft, alignCenter, justify, alignRight
    case paste, showWritingTools
}
