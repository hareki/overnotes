import OvernotesCore

extension NotesCommand {
    /// The titles that lead to the command from the menu bar.
    package var menuPath: [String] {
        switch self {
        case .title: ["Format", "Title"]
        case .heading: ["Format", "Heading"]
        case .subheading: ["Format", "Subheading"]
        case .body: ["Format", "Body"]
        case .monostyled: ["Format", "Monostyled"]
        case .bulletedList: ["Format", "Bulleted List"]
        case .dashedList: ["Format", "Dashed List"]
        case .numberedList: ["Format", "Numbered List"]
        case .blockQuote: ["Format", "Block Quote"]
        case .checklist: ["Format", "Checklist"]
        case .markAsChecked: ["Format", "Mark as Checked"]
        case .bold: ["Format", "Font", "Bold"]
        case .italic: ["Format", "Font", "Italic"]
        case .underline: ["Format", "Font", "Underline"]
        case .strikethrough: ["Format", "Font", "Strikethrough"]
        case .highlight: ["Format", "Font", "Highlight"]
        case .addLink: ["Edit", "Add Link…"]
        case .paste: ["Edit", "Paste"]
        case .showWritingTools: ["Edit", "Writing Tools", "Show Writing Tools"]
        }
    }
}
