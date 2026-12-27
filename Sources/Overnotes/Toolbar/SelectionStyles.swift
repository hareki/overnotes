import AppKit
import OvernotesCore

/// The styles that the toolbar shows as switched on.
struct SelectionStyles: Equatable {
    /// Inline styles that all of the selected text has.
    var inline: Set<NotesCommand> = []
    var paragraph: NotesCommand?
    var alignment = NotesCommand.alignLeft

    init() {}

    /// - Parameter text: nil for a block quote, which Notes fails to describe.
    init(of text: NSAttributedString?) {
        guard let text, text.length > 0 else {
            paragraph = .blockQuote
            return
        }
        let first = text.attributes(at: 0, effectiveRange: nil)
        let description = ParagraphDescription(first)
        paragraph = description.command
        alignment = description.alignment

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

extension ParagraphDescription {
    fileprivate var command: NotesCommand? {
        if isChecklist { return .checklist }
        if listPrefix.hasPrefix("dash") { return .dashedList }
        if listPrefix.hasPrefix("bullet") { return .bulletedList }
        if !listPrefix.isEmpty { return .numberedList }
        if isMonostyled { return .monostyled }
        let styles: [(String, NotesCommand)] = [
            ("Title", .title), ("Heading", .heading), ("Subheading", .subheading), ("Body", .body),
        ]
        return styles.first { styleName.hasPrefix($0.0) }?.1
    }
}
