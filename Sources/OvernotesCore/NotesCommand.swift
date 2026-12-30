/// A command in Notes' menu bar. Paragraph styles go by the name of the command that
/// sets them.
public enum NotesCommand: CaseIterable, Sendable {
    case title, heading, subheading, body, monostyled
    case bulletedList, dashedList, numberedList, blockQuote, checklist, markAsChecked
    case bold, italic, underline, strikethrough, highlight, addLink
    case paste, showWritingTools
}
