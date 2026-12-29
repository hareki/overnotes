import Foundation

/// How Notes orders the notes of a folder. Pinned notes always come first.
public struct NoteOrder: Equatable, Sendable {
    public enum Key: Int, Sendable {
        case dateEdited = 1, dateCreated, title
    }

    public let key: Key
    /// The oldest first, or titles from Z to A.
    public let isReversed: Bool

    public init(_ key: Key, isReversed: Bool = false) {
        self.key = key
        self.isReversed = isReversed
    }

    /// - Parameter value: What the database has for a folder: the key in the tens and the
    ///   direction in the ones. Nil for a folder that follows Notes' settings.
    init?(databaseValue value: Int64) {
        guard let key = Key(rawValue: Int(value / 10)) else { return nil }
        self.init(key, isReversed: value % 10 == 1)
    }

    /// - Parameter title: The menu item for the order from Notes' settings, such as
    ///   "Default (Date Edited)".
    public init?(defaultMenuItem title: String) {
        switch title {
        case "Default (Date Edited)": self.init(.dateEdited)
        case "Default (Date Created)": self.init(.dateCreated)
        case "Default (Title)": self.init(.title)
        default: return nil
        }
    }

    func areInOrder(_ first: FolderContents.Note, _ second: FolderContents.Note) -> Bool {
        if first.isPinned != second.isPinned { return first.isPinned }
        let byTitle = first.title.localizedStandardCompare(second.title)
        let comparisons = switch key {
        case .dateEdited: [second.edited.compare(first.edited), byTitle]
        case .dateCreated: [second.created.compare(first.created), byTitle]
        case .title: [byTitle, second.edited.compare(first.edited)]
        }
        return comparisons.first { $0 != .orderedSame } == (isReversed ? .orderedDescending : .orderedAscending)
    }
}

/// The notes of one folder.
public struct FolderContents: Equatable, Sendable {
    struct Note: Equatable, Sendable {
        let identifier: String
        let title: String
        let created: Date
        let edited: Date
        let isPinned: Bool
    }

    let notes: [Note]
    /// Nil when the folder follows Notes' settings.
    let order: NoteOrder?

    /// The identifiers of the notes, from the top of the list to its end.
    /// - Parameter defaultOrder: The order in Notes' settings. Asking for it takes a while.
    /// - Returns: Nil if the folder follows the default order and that is not known.
    public func listed(defaultOrder: @autoclosure () -> NoteOrder?) -> [String]? {
        (order ?? defaultOrder()).map { notes.sorted(by: $0.areInOrder).map(\.identifier) }
    }
}
