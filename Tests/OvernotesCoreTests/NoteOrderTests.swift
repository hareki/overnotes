import Foundation
import Testing
@testable import OvernotesCore

@Suite struct NoteOrders {
    /// Each key puts them in an order of its own.
    private let notes = [
        note("a", "Note 10", created: 2, edited: 9),
        note("b", "note 2", created: 3, edited: 8),
        note("c", "Émile", created: 1, edited: 7),
        note("pin", "Zebra", created: 0, edited: 0, isPinned: true),
    ]

    @Test(arguments: [
        (NoteOrder(.dateEdited), ["pin", "a", "b", "c"]),
        (NoteOrder(.dateEdited, isReversed: true), ["pin", "c", "b", "a"]),
        (NoteOrder(.dateCreated), ["pin", "b", "a", "c"]),
        (NoteOrder(.dateCreated, isReversed: true), ["pin", "c", "a", "b"]),
        (NoteOrder(.title), ["pin", "c", "b", "a"]),
        (NoteOrder(.title, isReversed: true), ["pin", "a", "b", "c"]),
    ])
    func keepsPinnedNotesOnTop(order: NoteOrder, expected: [String]) {
        #expect(FolderContents(notes: notes, order: order).listed(defaultOrder: NoteOrder(.title)) == expected)
    }

    @Test func breaksTiesLikeNotes() {
        let sameDate = FolderContents(notes: [note("b", "B"), note("a", "A")], order: nil)
        #expect(sameDate.listed(defaultOrder: NoteOrder(.dateCreated)) == ["a", "b"])
        #expect(sameDate.listed(defaultOrder: NoteOrder(.dateCreated, isReversed: true)) == ["b", "a"])

        let sameTitle = FolderContents(notes: [note("old", "A", edited: 1), note("new", "A", edited: 2)], order: nil)
        #expect(sameTitle.listed(defaultOrder: NoteOrder(.title)) == ["new", "old"])
        #expect(sameTitle.listed(defaultOrder: NoteOrder(.title, isReversed: true)) == ["old", "new"])
    }

    @Test func needsTheDefaultOrderOnlyWithoutItsOwn() {
        let notes = [note("a", "A")]
        #expect(FolderContents(notes: notes, order: nil).listed(defaultOrder: nil) == nil)
        #expect(FolderContents(notes: notes, order: NoteOrder(.title)).listed(defaultOrder: nil) == ["a"])
    }

    @Test func readsTheDatabase() {
        #expect(NoteOrder(databaseValue: 0) == nil)
        #expect(NoteOrder(databaseValue: 10) == NoteOrder(.dateEdited))
        #expect(NoteOrder(databaseValue: 20) == NoteOrder(.dateCreated))
        #expect(NoteOrder(databaseValue: 31) == NoteOrder(.title, isReversed: true))
        #expect(NoteOrder(databaseValue: 90) == nil)
    }

    @Test func readsTheMenu() {
        #expect(NoteOrder(defaultMenuItem: "Default (Date Edited)") == NoteOrder(.dateEdited))
        #expect(NoteOrder(defaultMenuItem: "Default (Date Created)") == NoteOrder(.dateCreated))
        #expect(NoteOrder(defaultMenuItem: "Default (Title)") == NoteOrder(.title))
        #expect(NoteOrder(defaultMenuItem: "Title") == nil)
    }
}

private func note(
    _ identifier: String, _ title: String, created: Double = 0, edited: Double = 0, isPinned: Bool = false
) -> FolderContents.Note {
    FolderContents.Note(
        identifier: identifier, title: title, created: Date(timeIntervalSinceReferenceDate: created),
        edited: Date(timeIntervalSinceReferenceDate: edited), isPinned: isPinned)
}
