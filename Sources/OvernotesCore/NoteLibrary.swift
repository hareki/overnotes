import Foundation

public struct NoteFolder: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let identifier: String
    public let name: String
    /// The account and the folders around this one, outermost first.
    public let location: [String]

    public var path: [String] { location + [name] }
}

public struct NoteSummary: Identifiable, Equatable, Sendable {
    public let id: Int64
    /// The UUID that links to the note carry.
    public let identifier: String
    public let title: String
    public let snippet: String
    public let folder: NoteFolder
    /// When the note was last opened or changed, whichever came later.
    public let lastUsed: Date
    public let isLocked: Bool
}

/// Something Quick Open can take you to.
public enum NoteDestination: Identifiable, Equatable, Sendable {
    case note(NoteSummary)
    case folder(NoteFolder)

    /// Unique across notes and folders, which share one table in Notes' database.
    public var id: Int64 {
        switch self {
        case .note(let note): note.id
        case .folder(let folder): folder.id
        }
    }

    public var title: String {
        switch self {
        case .note(let note): note.title
        case .folder(let folder): folder.name
        }
    }

    public var url: URL {
        switch self {
        case .note(let note): Self.url(ofNote: note.identifier)
        case .folder(let folder): Self.url(for: "showFolder", folder.identifier)
        }
    }

    public static func url(ofNote identifier: String) -> URL { url(for: "showNote", identifier) }

    private static func url(for action: String, _ identifier: String) -> URL {
        URL(string: "applenotes://\(action)")!
            .appending(queryItems: [URLQueryItem(name: "identifier", value: identifier)])
    }
}

public struct SearchResult: Identifiable, Equatable, Sendable {
    public let destination: NoteDestination
    /// The characters of the title that the query matched.
    public let matched: [String.Index]
    /// The snippet from where the query matched it, when the title did not.
    public let excerpt: String?

    public var id: Int64 { destination.id }

    public init(_ destination: NoteDestination, matched: [String.Index] = [], excerpt: String? = nil) {
        self.destination = destination
        self.matched = matched
        self.excerpt = excerpt
    }
}

/// The notes and folders a person can see in Notes.
public struct NoteLibrary: Equatable, Sendable {
    public let folders: [NoteFolder]
    /// Last used first.
    public let notes: [NoteSummary]

    /// More than anyone scrolls through before typing another letter.
    static let resultLimit = 100

    public init(folders: [NoteFolder] = [], notes: [NoteSummary]) {
        self.folders = folders
        self.notes = notes.sorted { $0.lastUsed > $1.lastUsed }
    }

    public func notes(in folder: NoteFolder) -> [NoteSummary] {
        notes.filter { $0.folder.id == folder.id }
    }

    /// What to list for `query`, best first. Without a query, these are the recent
    /// notes. The note that is already open comes last, so that the first result
    /// is the previous note.
    public func results(for query: String, openNote: String?) -> [SearchResult] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let results = query.isEmpty ? recents(openNote: openNote) : matches(for: FuzzyQuery(query))
        return Array(results.prefix(Self.resultLimit))
    }

    private func recents(openNote: String?) -> [SearchResult] {
        let open = notes.filter { $0.identifier == openNote }
        return (notes.filter { $0.identifier != openNote } + open).map { SearchResult(.note($0)) }
    }

    /// Titles by how well they match, then the notes whose snippet contains the query.
    private func matches(for query: FuzzyQuery) -> [SearchResult] {
        var titles: [(result: SearchResult, score: Int)] = []
        var others: [NoteSummary] = []
        for destination in folders.map(NoteDestination.folder) + notes.map(NoteDestination.note) {
            if let match = FuzzyMatch(query, in: destination.title) {
                titles.append((SearchResult(destination, matched: match.matched), match.score))
            } else if case .note(let note) = destination {
                others.append(note)
            }
        }
        // Snippets take the longest to search, and come after every title in a list that
        // only goes so far.
        var snippets: [SearchResult] = []
        for note in others {
            guard titles.count + snippets.count < Self.resultLimit else { break }
            if let found = FuzzyMatch.range(of: query, in: note.snippet) {
                snippets.append(SearchResult(.note(note), excerpt: String(note.snippet[found.lowerBound...])))
            }
        }
        return titles.sorted { $0.score > $1.score }.map(\.result) + snippets
    }
}
