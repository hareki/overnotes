import Foundation
import Testing
@testable import OvernotesCore

@Suite struct NoteLibraries {
    private static let work = NoteFolder(id: 1, identifier: "work", name: "Work", location: ["iCloud"])

    private static func note(_ id: Int64, _ title: String, snippet: String = "") -> NoteSummary {
        NoteSummary(
            id: id, identifier: "note-\(id)", title: title, snippet: snippet, folder: work,
            lastUsed: Date(timeIntervalSinceReferenceDate: Double(id)), isLocked: false)
    }

    private let library = NoteLibrary(folders: [work], notes: [
        note(10, "Garden plan", snippet: "Network cables for the shed"),
        note(11, "Workout"),
        note(12, "Reading list", snippet: "Novels"),
    ])

    private func titles(_ query: String, openNote: String? = nil) -> [String] {
        library.results(for: query, openNote: openNote).map(\.destination.title)
    }

    @Test func listsRecentNotesWithTheOpenOneLast() {
        #expect(titles("") == ["Reading list", "Workout", "Garden plan"])
        #expect(titles(" ", openNote: "note-12") == ["Workout", "Garden plan", "Reading list"])
        #expect(titles("", openNote: "gone") == ["Reading list", "Workout", "Garden plan"])
    }

    @Test func ranksTitlesOfNotesAndFoldersAboveSnippets() {
        #expect(titles("work", openNote: "note-11") == ["Work", "Workout", "Garden plan"])
        #expect(library.results(for: "work", openNote: nil).map(\.excerpt) == [nil, nil, "work cables for the shed"])
    }

    @Test func reportsWhereTheTitleMatched() throws {
        let result = try #require(library.results(for: "rl", openNote: nil).first)
        #expect(result.matched.map { result.destination.title[$0] } == ["R", "l"])
    }

    @Test func findsVietnameseWithoutItsDiacritics() {
        let library = NoteLibrary(notes: [
            Self.note(2, "Đà Nẵng trip"), Self.note(1, "Weekend", snippet: "Drive along đường Trần Phú"),
        ])
        func matches(_ query: String) -> [String] {
            library.results(for: query, openNote: nil).map { result in
                result.excerpt ?? String(result.matched.map { result.destination.title[$0] })
            }
        }
        #expect(matches("da nang") == ["ĐàNẵng"])
        #expect(matches("ĐÀ") == ["Đà"])
        #expect(matches("duong") == ["đường Trần Phú"])
        #expect(matches("đường") == ["đường Trần Phú"])
    }

    @Test func limitsTheResults() {
        let library = NoteLibrary(notes: (1...500).map { Self.note($0, "Note \($0)") })
        #expect(library.results(for: "", openNote: nil).count == NoteLibrary.resultLimit)
        #expect(library.results(for: "note", openNote: nil).count == NoteLibrary.resultLimit)
    }

    @Test func linksToNotesAndFolders() {
        #expect(NoteDestination.note(Self.note(7, "")).url.absoluteString == "applenotes://showNote?identifier=note-7")
        #expect(NoteDestination.folder(Self.work).url.absoluteString == "applenotes://showFolder?identifier=work")
    }

    @Test func writesDaysLikeNotes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try Date("2026-12-27T01:00:00Z", strategy: .iso8601)
        func day(_ date: String) throws -> String {
            try Date(date, strategy: .iso8601)
                .relativeDay(to: now, calendar: calendar, locale: Locale(identifier: "en_US"))
        }
        #expect(try day("2026-12-27T00:10:00Z") == "Today")
        #expect(try day("2026-12-28T09:00:00Z") == "Today")
        #expect(try day("2026-12-26T23:50:00Z") == "Yesterday")
        #expect(try day("2026-12-21T12:00:00Z") == "Monday")
        #expect(try day("2026-12-20T12:00:00Z") == "12/20/2026")
    }
}
