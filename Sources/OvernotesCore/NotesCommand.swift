/// A command in Notes' menu bar. `NoteBody.Paragraph.Style.command` is the one that sets a
/// paragraph style.
public enum NotesCommand: CaseIterable, Sendable {
    case title, heading, subheading, body, monostyled
    case bulletedList, dashedList, numberedList, blockQuote, checklist, markAsChecked
    case bold, italic, underline, strikethrough, highlight, addLink
    case paste, showWritingTools
}
