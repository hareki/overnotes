import ApplicationServices
import OvernotesAccessibility
import OvernotesCore

/// The list of notes beside the editor. The gallery has none while it shows a note.
struct NoteList {
    private static let identifierPrefix = "ICMNoteListTableView"

    private let table: AXUIElement

    init?(shownIn window: AXUIElement) {
        // Folders and the text of a note can be long, and hold no list.
        let table = window.firstDescendant(depth: 6, notInside: [kAXOutlineRole, kAXTextAreaRole]) { element, role in
            let identifier: String? = role == kAXTableRole ? element.value(kAXIdentifierAttribute) : nil
            return identifier?.hasPrefix(Self.identifierPrefix) == true ? element : nil
        }
        guard let table else { return nil }
        self.table = table
        // Selecting a row opens its note, which may take longer than other answers.
        table.limitWaiting(to: 5)
    }

    var hasFocus: Bool { table.value(kAXFocusedAttribute) ?? false }

    /// Selects the closest note above or below the selected one, which also opens it.
    /// Returns its identifier.
    func select(_ step: ListStep) -> String? {
        let rows: [AXUIElement] = table.value(kAXRowsAttribute) ?? []
        let selected: [AXUIElement] = table.value(kAXSelectedRowsAttribute) ?? []
        let start = selected.first.flatMap(rows.firstIndex(of:))
        for position in step.positions(from: start, count: rows.count) {
            guard let note = Self.note(in: rows[position]) else { continue }
            guard table.set(kAXSelectedRowsAttribute, to: [rows[position]] as CFArray) else { return nil }
            reveal(rows[position])
            return note
        }
        return nil
    }

    /// Scrolls a row to the middle unless it is well in sight. A selection set from outside
    /// does not scroll the list, and a heading can float over the rows at its top.
    private func reveal(_ row: AXUIElement) {
        guard let scrollArea = table.parent,
              let scrollBar: AXUIElement = scrollArea.value(kAXVerticalScrollBarAttribute),
              let list = table.frame, let visible = scrollArea.frame, let row = row.frame,
              list.height > visible.height,
              row.maxY > visible.maxY - row.height || row.minY < visible.minY + row.height
        else { return }
        let top = list.maxY - row.midY - visible.height / 2
        let position = min(max(top / (list.height - visible.height), 0), 1)
        scrollBar.set(kAXValueAttribute, to: position as CFNumber)
    }

    /// Nil for a heading, such as the one above pinned notes.
    private static func note(in row: AXUIElement) -> String? {
        row.children.flatMap(\.children).compactMap(NoteEditor.noteIdentifier).first
    }
}
