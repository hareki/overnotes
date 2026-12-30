import AppKit
import Synchronization
import UniformTypeIdentifiers

/// Puts styled text on the clipboard for one paste, then gives the clipboard back.
public struct BorrowedClipboard {
    fileprivate typealias Items = [[NSPasteboard.PasteboardType: Data]]

    /// Asks clipboard managers not to record an entry (nspasteboard.org).
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Marks content that still has to come over from another device.
    private static let remote = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

    private let clipboard: NSPasteboard
    private let saved: Items
    private let changeCount: Int

    fileprivate init(_ clipboard: NSPasteboard, saved: Items, holding content: NotesRichText) {
        self.clipboard = clipboard
        self.saved = saved
        Self.write([[
            .init(NotesRichText.pasteboardType): content.archive,
            .string: Data(content.text.utf8),
        ]], to: clipboard)
        changeCount = clipboard.changeCount
    }

    /// Does nothing if something was copied in the meantime.
    public func restore() {
        guard clipboard.changeCount == changeCount else { return }
        Self.write(saved, to: clipboard)
    }

    /// Nil if not all of it can be put back.
    fileprivate static func read(_ clipboard: NSPasteboard) -> Items? {
        guard clipboard.types?.contains(remote) != true else { return nil }
        var items: Items = []
        for item in clipboard.pasteboardItems ?? [] {
            var content: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    content[type] = data
                // macOS offers plain text for other types, even if it then fails to make it.
                } else if UTType(type.rawValue)?.conforms(to: .plainText) != true {
                    return nil
                }
            }
            if content.isEmpty, !item.types.isEmpty { return nil }
            items.append(content)
        }
        return items
    }

    private static func write(_ contents: Items, to clipboard: NSPasteboard) {
        // The loan must not reach other devices. The return stays here as well, since
        // the original may have been private to this Mac, which nothing tells.
        clipboard.prepareForNewContents(with: .currentHostOnly)
        clipboard.writeObjects(contents.map { content in
            let item = NSPasteboardItem()
            for (type, data) in content { item.setData(data, forType: type) }
            item.setData(Data(), forType: transient)
            return item
        })
    }
}

/// Asks for the clipboard, which takes a copy of what is on it first.
///
/// That happens on a thread of its own: an app may make the data only once somebody wants it,
/// and then takes as long as it likes.
public final class ClipboardRequest: @unchecked Sendable {
    /// AppKit crashes when two threads read a clipboard, and an earlier request may still wait
    /// for a slow app.
    private static let isReading = Mutex(false)

    private let clipboard: NSPasteboard
    private let changeCount: Int
    /// Nil until the copy is made, and then holds nil if that failed.
    private let copy: Mutex<BorrowedClipboard.Items??>

    /// Fails at once while an earlier request is not answered.
    public init(_ clipboard: NSPasteboard = .general) {
        self.clipboard = clipboard
        let isFree = Self.isReading.withLock { isReading in
            defer { isReading = true }
            return !isReading
        }
        changeCount = isFree ? clipboard.changeCount : 0
        copy = Mutex(isFree ? nil : .some(nil))
        guard isFree else { return }
        Thread.detachNewThread { [self] in
            let items = BorrowedClipboard.read(self.clipboard)
            Self.isReading.withLock { $0 = false }
            copy.withLock { $0 = .some(items) }
        }
    }

    public var isAnswered: Bool { copy.withLock { $0 != nil } }

    /// Fails, leaving the clipboard alone, when its content could not be put back, or changed
    /// since the request.
    public func borrow(for content: NotesRichText) -> BorrowedClipboard? {
        guard let saved = copy.withLock({ $0 ?? nil }), clipboard.changeCount == changeCount else { return nil }
        return BorrowedClipboard(clipboard, saved: saved, holding: content)
    }
}
