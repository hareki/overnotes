import AppKit
import Testing
@testable import OvernotesCore

/// On a clipboard of their own. The one of the user stays out of this. One at a time, as only one
/// request is ever read.
@Suite(.serialized) final class BorrowedClipboards {
    private let clipboard = NSPasteboard.withUniqueName()
    private let content = NotesRichText(runs: [StyledRun("link")])
    private let marker = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    deinit { clipboard.releaseGlobally() }

    /// An app that makes its data only when asked for it.
    private final class Provider: NSObject, NSPasteboardItemDataProvider {
        let data: Data?, delay: TimeInterval
        init(_ data: Data?, after delay: TimeInterval = 0) {
            self.data = data
            self.delay = delay
        }
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            Thread.sleep(forTimeInterval: delay)
            if let data { item.setData(data, forType: type) }
        }
    }

    private func copy(_ contents: [NSPasteboard.PasteboardType: Data], from provider: Provider? = nil) {
        let item = NSPasteboardItem()
        for (type, data) in contents { item.setData(data, forType: type) }
        if let provider { item.setDataProvider(provider, forTypes: [.rtf]) }
        clipboard.clearContents()
        clipboard.writeObjects([item])
    }

    private func answeredRequest() async throws -> ClipboardRequest {
        let request = ClipboardRequest(clipboard)
        try await answer(to: request)
        return request
    }

    private func answer(to request: ClipboardRequest) async throws {
        for _ in 0..<500 where !request.isAnswered { try await Task.sleep(for: .milliseconds(2)) }
        #expect(request.isAnswered)
    }

    private var items: [[NSPasteboard.PasteboardType: Data]] {
        (clipboard.pasteboardItems ?? []).map { item in
            item.types.reduce(into: [:]) { if $1 != marker { $0[$1] = item.data(forType: $1) } }
        }
    }

    @Test func givesEverythingBack() async throws {
        let other = NSPasteboard.PasteboardType("dev.hareki.overnotes.other")
        // Some types only mark an item, and have no data.
        let mark = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        copy([.string: Data("text".utf8), other: Data([1, 2]), mark: Data()], from: Provider(Data("not really RTF".utf8)))
        let before = items
        let loan = try #require(try await answeredRequest().borrow(for: content))
        #expect(clipboard.string(forType: .string) == "link")
        #expect(clipboard.data(forType: .init(NotesRichText.pasteboardType)) != nil)
        loan.restore()
        #expect(items == before)
        #expect(before.first?.keys.contains(.rtf) == true && before.first?[mark] != nil)
    }

    @Test func borrowsAnEmptyClipboard() async throws {
        clipboard.clearContents()
        let loan = try #require(try await answeredRequest().borrow(for: content))
        loan.restore()
        #expect(items.isEmpty)
    }

    @Test func leavesTheClipboardAloneIfATypeCannotBeRead() async throws {
        copy([.string: Data("text".utf8)], from: Provider(nil))
        let count = clipboard.changeCount
        #expect(try await answeredRequest().borrow(for: content) == nil)
        #expect(clipboard.changeCount == count)
    }

    @Test func doesNotWaitForAnAppThatIsSlow() async throws {
        copy([:], from: Provider(Data("rtf".utf8), after: 0.3))
        let request = ClipboardRequest(clipboard)
        #expect(!request.isAnswered)
        #expect(request.borrow(for: content) == nil)

        // Two threads in one clipboard crash, so the next request does not wait either.
        let second = ClipboardRequest(clipboard)
        #expect(second.isAnswered && second.borrow(for: content) == nil)
        try await answer(to: request)
        #expect(try await answeredRequest().borrow(for: content) != nil)
    }

    @Test func neverOverwritesWhatWasCopiedSince() async throws {
        copy([.string: Data("old".utf8)])
        let request = try await answeredRequest()
        copy([.string: Data("new".utf8)])
        #expect(request.borrow(for: content) == nil)
        #expect(clipboard.string(forType: .string) == "new")

        let loan = try #require(try await answeredRequest().borrow(for: content))
        copy([.string: Data("newer".utf8)])
        loan.restore()
        #expect(clipboard.string(forType: .string) == "newer")
    }
}
