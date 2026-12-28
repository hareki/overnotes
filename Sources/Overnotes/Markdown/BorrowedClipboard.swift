import AppKit
import OvernotesCore

/// Puts styled text on the clipboard for one paste, then gives the clipboard back.
struct BorrowedClipboard {
    /// Asks clipboard managers not to record an entry (nspasteboard.org).
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Marks content that still has to come over from another device.
    private static let remote = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

    private let saved: [[NSPasteboard.PasteboardType: Data]]
    private let changeCount: Int

    /// Fails, leaving the clipboard alone, when its content could not be put back or
    /// would take a while to read.
    init?(holding runs: [StyledRun], as paragraph: NotesRichText.Paragraph?) {
        let clipboard = NSPasteboard.general
        guard clipboard.types?.contains(Self.remote) != true else { return nil }
        let items = clipboard.pasteboardItems ?? []
        saved = items.map { item in
            item.types.reduce(into: [:]) { $0[$1] = item.data(forType: $1) }
        }
        guard !zip(items, saved).contains(where: { !$0.types.isEmpty && $1.isEmpty }) else { return nil }

        Self.write([[
            .init(NotesRichText.pasteboardType): NotesRichText.archive(runs, as: paragraph),
            .string: Data(runs.map(\.text).joined().utf8),
        ]])
        changeCount = clipboard.changeCount
    }

    /// Does nothing if something was copied in the meantime.
    func restore() {
        guard NSPasteboard.general.changeCount == changeCount else { return }
        Self.write(saved)
    }

    private static func write(_ contents: [[NSPasteboard.PasteboardType: Data]]) {
        let clipboard = NSPasteboard.general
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
