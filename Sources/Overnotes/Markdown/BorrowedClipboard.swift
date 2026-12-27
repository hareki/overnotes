import AppKit
import OvernotesCore

/// Puts styled text on the clipboard for one paste, then gives the clipboard back.
struct BorrowedClipboard {
    /// Asks clipboard managers not to record an entry (nspasteboard.org).
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let saved: [[NSPasteboard.PasteboardType: Data]]

    /// Fails, leaving the clipboard alone, when its content could not be put back.
    init?(for paste: Conversion.Paste) {
        let clipboard = NSPasteboard.general
        let items = clipboard.pasteboardItems ?? []
        saved = items.map { item in
            item.types.reduce(into: [:]) { $0[$1] = item.data(forType: $1) }
        }
        guard !zip(items, saved).contains(where: { !$0.types.isEmpty && $1.isEmpty }) else { return nil }

        Self.write([[
            .init(NotesRichText.pasteboardType): NotesRichText.archive(paste.runs, in: paste.paragraph),
            .string: Data(paste.runs.map(\.text).joined().utf8),
        ]])
    }

    func restore() {
        Self.write(saved)
    }

    private static func write(_ contents: [[NSPasteboard.PasteboardType: Data]]) {
        let clipboard = NSPasteboard.general
        // Neither the loan nor the return is news for other devices.
        clipboard.prepareForNewContents(with: .currentHostOnly)
        clipboard.writeObjects(contents.map { content in
            let item = NSPasteboardItem()
            for (type, data) in content { item.setData(data, forType: type) }
            item.setData(Data(), forType: transient)
            return item
        })
    }
}
