import Foundation
import SQLite3

/// Reads the database that Notes keeps its notes in, and never writes to it.
/// The file is open for as long as the store exists.
public actor NoteStore {
    public enum Failure: Error, Equatable {
        /// macOS keeps other apps out of Notes' files until the user allows it.
        case accessDenied
        case unreadable(String)
    }

    public static let notesDatabase = URL.homeDirectory
        .appending(path: "Library/Group Containers/group.com.apple.notes/NoteStore.sqlite")

    private let url: URL
    private var connection: Database?
    private var loadedVersion: Int64?

    public init(url: URL = notesDatabase) { self.url = url }

    /// Everything Quick Open lists, or nil when nothing changed since the last call.
    public func changedLibrary() throws -> NoteLibrary? {
        let database = try database()
        // Moves whenever Notes commits a change, and costs next to nothing to ask.
        let version = try database.rows("PRAGMA data_version") { $0.integer(0) }.first
        guard version != loadedVersion else { return nil }
        let folders = try folders(in: database)
        let notes = try notes(in: database, folders: Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) }))
        loadedVersion = version
        return NoteLibrary(folders: folders, notes: notes)
    }

    /// Fails for locked notes, which are encrypted.
    public func body(of note: NoteSummary) throws -> NoteBody {
        try Task.checkCancellation()
        let database = try database()
        let inlineTexts = try database.rows("""
            SELECT ZIDENTIFIER, ZALTTEXT FROM ZICCLOUDSYNCINGOBJECT WHERE ZNOTE1 = ? AND ZALTTEXT IS NOT NULL
            """, note.id) { ($0.text(0), $0.text(1)) }
        let bodies = try database.rows("SELECT ZDATA FROM ZICNOTEDATA WHERE ZNOTE = ?", note.id) { $0.data(0) }
        guard let body = bodies.first else { throw NoteBody.Unreadable() }
        return try NoteBody(compressed: body, inlineTexts: Dictionary(inlineTexts) { $1 })
    }

    /// Everything in the folder that has `note` in it. Empty when there is no such note.
    public func folderContents(around note: String) throws -> FolderContents {
        let rows = try database().rows("""
            SELECT note.ZIDENTIFIER, IFNULL(note.ZTITLE1, ''), note.ZCREATIONDATE3, note.ZMODIFICATIONDATE1,
                note.ZISPINNED, folder.ZCUSTOMNOTESORTTYPEVALUE
            FROM (\(Self.shownNotes)) note
                JOIN ZICCLOUDSYNCINGOBJECT folder ON folder.Z_PK = note.ZFOLDER
            WHERE folder.Z_PK = (SELECT ZFOLDER FROM (\(Self.shownNotes)) WHERE ZIDENTIFIER = ?)
            """, note) { row in
            let note = FolderContents.Note(
                identifier: row.text(0), title: row.text(1),
                created: Date(timeIntervalSinceReferenceDate: row.double(2)),
                edited: Date(timeIntervalSinceReferenceDate: row.double(3)), isPinned: row.integer(4) != 0)
            return (note, NoteOrder(databaseValue: row.integer(5)))
        }
        return FolderContents(notes: rows.map(\.0), order: rows.first?.1)
    }

    private static let shownNotes = """
        SELECT * FROM ZICCLOUDSYNCINGOBJECT
        WHERE Z_ENT = (SELECT Z_ENT FROM Z_PRIMARYKEY WHERE Z_NAME = 'ICNote')
            AND IFNULL(ZMARKEDFORDELETION, 0) = 0 AND IFNULL(ZNEEDSINITIALFETCHFROMCLOUD, 0) = 0
        """

    /// Walks down from the accounts, which leaves out folders inside a deleted one.
    /// Folder type 1 is Recently Deleted, and 2 is a smart folder.
    private func folders(in database: Database) throws -> [NoteFolder] {
        try database.rows("""
            WITH RECURSIVE
            candidate AS (
                SELECT Z_PK AS id, ZIDENTIFIER AS identifier, IFNULL(ZTITLE2, '') AS name,
                    ZPARENT AS parent, ZACCOUNT8 AS account
                FROM ZICCLOUDSYNCINGOBJECT
                WHERE Z_ENT = (SELECT Z_ENT FROM Z_PRIMARYKEY WHERE Z_NAME = 'ICFolder')
                    AND IFNULL(ZMARKEDFORDELETION, 0) = 0 AND IFNULL(ZFOLDERTYPE, 0) NOT IN (1, 2)
            ),
            folder(id, identifier, name, location) AS (
                SELECT c.id, c.identifier, c.name, IFNULL(a.ZNAME, '')
                FROM candidate c LEFT JOIN ZICCLOUDSYNCINGOBJECT a ON a.Z_PK = c.account
                WHERE c.parent IS NULL
                UNION ALL
                SELECT c.id, c.identifier, c.name, folder.location || char(10) || folder.name
                FROM candidate c JOIN folder ON c.parent = folder.id
            )
            SELECT id, identifier, name, location FROM folder
            """) { row in
            NoteFolder(
                id: row.integer(0), identifier: row.text(1), name: row.text(2),
                location: row.text(3).split(separator: "\n").map(String.init))
        }
    }

    /// Notes outside `folders` are in Recently Deleted.
    private func notes(in database: Database, folders: [NoteFolder.ID: NoteFolder]) throws -> [NoteSummary] {
        try database.rows("""
            SELECT Z_PK, ZIDENTIFIER, IFNULL(NULLIF(ZTITLE1, ''), 'New Note'), ZSNIPPET, ZFOLDER,
                MAX(IFNULL(ZMODIFICATIONDATE1, 0), IFNULL(ZLASTOPENEDDATE, 0)), ZISPASSWORDPROTECTED
            FROM (\(Self.shownNotes))
            """) { row in
            folders[row.integer(4)].map { folder in
                NoteSummary(
                    id: row.integer(0), identifier: row.text(1), title: row.text(2), snippet: row.text(3),
                    folder: folder, lastUsed: Date(timeIntervalSinceReferenceDate: row.double(5)),
                    isLocked: row.integer(6) != 0)
            }
        }.compactMap(\.self)
    }

    private func database() throws -> Database {
        if let connection { return connection }
        let database = try Database(reading: url)
        connection = database
        return database
    }
}

/// A read-only SQLite connection. Notes can keep writing while it is open.
private final class Database {
    private let handle: OpaquePointer

    init(reading url: URL) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard let handle, status == SQLITE_OK else {
            sqlite3_close_v2(handle)
            // SQLite does not reliably keep the errno, so ask the file itself.
            let descriptor = open(url.path, O_RDONLY)
            if descriptor < 0, errno == EPERM || errno == EACCES { throw NoteStore.Failure.accessDenied }
            if descriptor >= 0 { Darwin.close(descriptor) }
            throw NoteStore.Failure.unreadable(String(cString: sqlite3_errstr(status)))
        }
        sqlite3_busy_timeout(handle, 250)
        self.handle = handle
    }

    deinit { sqlite3_close_v2(handle) }

    /// Runs the query to its end, because an unfinished one would keep Notes from
    /// tidying up its write-ahead log.
    func rows<Value>(_ sql: String, _ key: (any Key)? = nil, _ read: (Row) -> Value) throws -> [Value] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure }
        key?.bind(to: statement)

        var values: [Value] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: values.append(read(Row(statement: statement)))
            case SQLITE_DONE: return values
            default: throw failure
            }
        }
    }

    private var failure: NoteStore.Failure { .unreadable(String(cString: sqlite3_errmsg(handle))) }

    /// What a query looks for, in place of its question mark.
    protocol Key {
        func bind(to statement: OpaquePointer)
    }

    struct Row {
        let statement: OpaquePointer

        func integer(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
        func double(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }

        func text(_ column: Int32) -> String {
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
        }

        func data(_ column: Int32) -> Data {
            sqlite3_column_blob(statement, column).map {
                Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, column)))
            } ?? Data()
        }
    }
}

extension Int64: Database.Key {
    fileprivate func bind(to statement: OpaquePointer) { sqlite3_bind_int64(statement, 1, self) }
}

extension String: Database.Key {
    fileprivate func bind(to statement: OpaquePointer) {
        // Has SQLite make a copy, because the string is gone after this call.
        let copies = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, self, -1, copies)
    }
}
