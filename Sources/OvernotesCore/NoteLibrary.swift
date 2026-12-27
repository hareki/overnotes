import Foundation

public struct NoteFolder: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let identifier: String
    public let name: String
    /// The account and the folders around this one, outermost first.
    public let location: [String]

    public var path: [String] { location + [name] }

    public init(id: Int64, identifier: String, name: String, location: [String]) {
        self.id = id
        self.identifier = identifier
        self.name = name
        self.location = location
    }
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

    public init(
        id: Int64, identifier: String, title: String, snippet: String, folder: NoteFolder,
        lastUsed: Date, isLocked: Bool
    ) {
        self.id = id
        self.identifier = identifier
        self.title = title
        self.snippet = snippet
        self.folder = folder
        self.lastUsed = lastUsed
        self.isLocked = isLocked
    }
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
        let (action, identifier) = switch self {
        case .note(let note): ("showNote", note.identifier)
        case .folder(let folder): ("showFolder", folder.identifier)
        }
        return URL(string: "applenotes://\(action)")!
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

    public init(folders: [NoteFolder] = [], notes: [NoteSummary] = []) {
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
        let results = query.isEmpty ? recents(openNote: openNote) : matches(for: query)
        return Array(results.prefix(Self.resultLimit))
    }

    private func recents(openNote: String?) -> [SearchResult] {
        let open = notes.filter { $0.identifier == openNote }
        return (notes.filter { $0.identifier != openNote } + open).map { SearchResult(.note($0)) }
    }

    /// Titles by how well they match, then the notes whose snippet contains the query.
    private func matches(for query: String) -> [SearchResult] {
        let query = query.withFoldableD
        var titles: [(result: SearchResult, score: Int)] = []
        var snippets: [SearchResult] = []
        for destination in folders.map(NoteDestination.folder) + notes.map(NoteDestination.note) {
            if let match = FuzzyMatch(query, in: destination.title.withFoldableD) {
                titles.append((SearchResult(destination, matched: match.matched), match.score))
            } else if case .note(let note) = destination,
                      let found = note.snippet.withFoldableD
                          .range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
                snippets.append(SearchResult(destination, excerpt: String(note.snippet[found.lowerBound...])))
            }
        }
        return titles.sorted { $0.score > $1.score }.map(\.result) + snippets
    }
}

extension String {
    /// The text with đ written as ď. To Unicode, đ is a letter of its own and not a d
    /// with a diacritic, so nobody would find it by typing d. ď takes up the same
    /// space, so indices into this text also fit the original.
    fileprivate var withFoldableD: String {
        String(decoding: utf16.map { $0 == 0x0111 ? 0x010F : $0 == 0x0110 ? 0x010E : $0 }, as: UTF16.self)
    }
}
