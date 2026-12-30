import Foundation
import SQLite3
import Testing
@testable import OvernotesCore

@Suite struct NoteStores {
    private let sample: SampleDatabase
    private let store: NoteStore

    init() throws {
        sample = try SampleDatabase()
        store = NoteStore(url: sample.url)
    }

    @Test func listsOnlyWhatNotesShows() async throws {
        let library = try #require(try await store.changedLibrary())
        #expect(library.folders.map(\.path) == [["iCloud", "Notes"], ["iCloud", "Notes", "Trips"]])
        #expect(library.notes.map(\.title) == ["Opened lately", "Packing", "New Note"])
        #expect(library.notes.map(\.isLocked) == [false, true, false])
        #expect(library.notes[1].folder.path == ["iCloud", "Notes", "Trips"])
        #expect(library.notes[0].lastUsed == Date(timeIntervalSinceReferenceDate: 900))
    }

    @Test func reloadsOnlyAfterAChange() async throws {
        #expect(try await store.changedLibrary() != nil)
        #expect(try await store.changedLibrary() == nil)
        sample.execute("UPDATE ZICCLOUDSYNCINGOBJECT SET ZTITLE1 = 'Renamed' WHERE Z_PK = 20")
        #expect(try await store.changedLibrary()?.notes.last?.title == "Renamed")
    }

    @Test func goesOnAfterAFailedRead() async throws {
        sample.execute("ALTER TABLE ZICCLOUDSYNCINGOBJECT RENAME TO away")
        await #expect(throws: NoteStore.Failure.self) { try await store.changedLibrary() }
        sample.execute("ALTER TABLE away RENAME TO ZICCLOUDSYNCINGOBJECT")
        #expect(try await store.changedLibrary()?.notes.isEmpty == false)
    }

    @Test func readsBodiesWithTheirHashtags() async throws {
        let runs = [
            Run("See ", .body),
            Run("\u{FFFC}", .body, attachment: ("tag", "com.apple.notes.inlinetextattachment.hashtag")),
        ]
        let hex = Run.compress(runs).map { String(format: "%02x", $0) }.joined()
        sample.execute("INSERT INTO ZICNOTEDATA VALUES (1, 20, x'\(hex)')")

        let note = try #require(try await store.changedLibrary()?.notes.last)
        #expect(try await store.body(of: note).paragraphs.map(\.text) == ["See #travel"])
    }

    @Test func readsTheFolderAroundANote() async throws {
        sample.execute("UPDATE ZICCLOUDSYNCINGOBJECT SET ZISPINNED = 1, ZCREATIONDATE3 = 50 WHERE Z_PK = 20")
        let contents = try await store.folderContents(around: "c")
        #expect(Set(contents.notes.map(\.identifier)) == ["a", "c"])
        #expect(contents.order == nil)
        let pinned = try #require(contents.notes.first { $0.isPinned })
        #expect(pinned.title == "")
        #expect(pinned.created == Date(timeIntervalSinceReferenceDate: 50))
        #expect(pinned.edited == Date(timeIntervalSinceReferenceDate: 100))

        sample.execute("UPDATE ZICCLOUDSYNCINGOBJECT SET ZCUSTOMNOTESORTTYPEVALUE = 21 WHERE Z_PK = 3")
        #expect(try await store.folderContents(around: "b").order == NoteOrder(.dateCreated, isReversed: true))
        for unknown in ["e", "missing", "notes"] {
            #expect(try await store.folderContents(around: unknown).notes.isEmpty)
        }
    }

    @Test func tellsAMissingPermissionFromOtherFailures() async throws {
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: sample.url.path)
        await #expect(throws: NoteStore.Failure.accessDenied) { try await store.changedLibrary() }
        // Once that is there, the same store goes on.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sample.url.path)
        #expect(try await store.changedLibrary() != nil)

        let missing = NoteStore(url: sample.url.appendingPathExtension("missing"))
        await #expect(throws: NoteStore.Failure.unreadable("unable to open database file")) {
            try await missing.changedLibrary()
        }
    }
}

/// A database with made-up notes in the few columns that Overnotes reads.
private final class SampleDatabase {
    let url = URL.temporaryDirectory.appending(path: "Overnotes-\(UUID().uuidString).sqlite")
    private var connection: OpaquePointer?

    init() throws {
        try #require(sqlite3_open(url.path, &connection) == SQLITE_OK)
        execute("""
            PRAGMA journal_mode = WAL;
            CREATE TABLE Z_PRIMARYKEY (Z_ENT INTEGER, Z_NAME TEXT);
            INSERT INTO Z_PRIMARYKEY VALUES (12, 'ICNote'), (14, 'ICAccount'), (15, 'ICFolder');
            CREATE TABLE ZICNOTEDATA (Z_PK INTEGER PRIMARY KEY, ZNOTE INTEGER, ZDATA BLOB);
            CREATE TABLE ZICCLOUDSYNCINGOBJECT (
                Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, ZIDENTIFIER TEXT, ZMARKEDFORDELETION INTEGER,
                ZNAME TEXT, ZTITLE2 TEXT, ZPARENT INTEGER, ZACCOUNT8 INTEGER, ZFOLDERTYPE INTEGER,
                ZTITLE1 TEXT, ZSNIPPET TEXT, ZFOLDER INTEGER, ZMODIFICATIONDATE1 REAL, ZLASTOPENEDDATE REAL,
                ZISPASSWORDPROTECTED INTEGER, ZNEEDSINITIALFETCHFROMCLOUD INTEGER, ZNOTE1 INTEGER, ZALTTEXT TEXT,
                ZISPINNED INTEGER, ZCREATIONDATE3 REAL, ZCUSTOMNOTESORTTYPEVALUE INTEGER
            );
            INSERT INTO ZICCLOUDSYNCINGOBJECT (Z_PK, Z_ENT, ZIDENTIFIER, ZNAME) VALUES (1, 14, 'account', 'iCloud');
            INSERT INTO ZICCLOUDSYNCINGOBJECT
                (Z_PK, Z_ENT, ZIDENTIFIER, ZTITLE2, ZPARENT, ZACCOUNT8, ZFOLDERTYPE, ZMARKEDFORDELETION)
            VALUES
                (2, 15, 'notes', 'Notes', NULL, 1, 0, 0),
                (3, 15, 'trips', 'Trips', 2, 1, 0, 0),
                (4, 15, 'trash', 'Recently Deleted', NULL, 1, 1, 0),
                (5, 15, 'smart', 'Tagged', NULL, 1, 2, 0),
                (6, 15, 'gone', 'Deleted folder', NULL, 1, 0, 1),
                (7, 15, 'inside', 'Inside a deleted folder', 6, 1, 0, 0);
            INSERT INTO ZICCLOUDSYNCINGOBJECT
                (Z_PK, Z_ENT, ZIDENTIFIER, ZTITLE1, ZFOLDER, ZMODIFICATIONDATE1, ZLASTOPENEDDATE,
                 ZISPASSWORDPROTECTED, ZMARKEDFORDELETION, ZNEEDSINITIALFETCHFROMCLOUD)
            VALUES
                (20, 12, 'a', NULL, 2, 100, NULL, 0, 0, 0),
                (21, 12, 'b', 'Packing', 3, 500, 400, 1, 0, NULL),
                (22, 12, 'c', 'Opened lately', 2, 200, 900, 0, 0, 0),
                (23, 12, 'd', 'In the trash', 4, 999, NULL, 0, 0, 0),
                (24, 12, 'e', 'Deleted', 2, 999, NULL, 0, 1, 0),
                (25, 12, 'f', 'Not fetched', 2, 999, NULL, 0, 0, 1);
            INSERT INTO ZICCLOUDSYNCINGOBJECT (Z_PK, Z_ENT, ZIDENTIFIER, ZNOTE1, ZALTTEXT)
            VALUES (30, 9, 'tag', 20, '#travel');
            """)
    }

    deinit {
        sqlite3_close(connection)
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
    }

    func execute(_ sql: String) {
        let status = sqlite3_exec(connection, sql, nil, nil, nil)
        #expect(status == SQLITE_OK, "\(String(cString: sqlite3_errmsg(connection)))")
    }
}
