import Foundation

/// A stretch of text with the inline styles Notes can give it.
public struct StyledRun: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var underline = false
    public var strikethrough = false
    public var highlight: Highlight?
    public var link: URL?

    public enum Highlight: UInt64, Sendable { case purple = 1, pink, orange, mint, blue }

    public init(_ text: String) { self.text = text }
}

/// The paragraph a pasted run belongs to. Raw values are the ones Notes stores.
public struct PastedParagraph: Equatable, Sendable {
    public enum Style: UInt64, Sendable {
        case title = 0, heading, subheading, body, monostyled
        case bulleted = 100, dashed, numbered, checklist
    }

    public var style: Style
    public var checked = false

    public init(_ style: Style, checked: Bool = false) {
        self.style = style
        self.checked = checked
    }
}

/// Encodes styled text the way Notes puts its own text on the pasteboard, so that
/// one paste carries exact native formatting.
///
/// The payload is a keyed archive of Notes' private `ICNotePasteboardData`, which
/// wraps the protobuf that Notes also uses for note bodies.
public enum NotesRichText {
    public static let pasteboardType = "com.apple.notes.richtext"

    public static func archive(_ runs: [StyledRun], in paragraph: PastedParagraph? = nil) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("ICNotePasteboardData", for: PasteboardData.self)
        archiver.encode(PasteboardData(encode(runs, in: paragraph)), forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    static func encode(_ runs: [StyledRun], in paragraph: PastedParagraph?) -> Data {
        var string = ProtobufWriter()
        string.write(Data(runs.map(\.text).joined().utf8), field: 2)
        for run in runs {
            string.write(encode(run, in: paragraph), field: 5)
        }
        return string.data
    }

    private static func encode(_ run: StyledRun, in paragraph: PastedParagraph?) -> Data {
        var writer = ProtobufWriter()
        writer.write(UInt64(run.text.utf16.count), field: 1)
        if let paragraph { writer.write(encode(paragraph), field: 2) }
        let emphasis: UInt64 = (run.bold ? 1 : 0) | (run.italic ? 2 : 0)
        if emphasis != 0 { writer.write(emphasis, field: 5) }
        if run.underline { writer.write(1, field: 6) }
        if run.strikethrough { writer.write(1, field: 7) }
        if let link = run.link { writer.write(Data(link.absoluteString.utf8), field: 9) }
        if let highlight = run.highlight { writer.write(highlight.rawValue, field: 14) }
        return writer.data
    }

    private static func encode(_ paragraph: PastedParagraph) -> Data {
        var writer = ProtobufWriter()
        writer.write(paragraph.style.rawValue, field: 1)
        writer.write(1, field: 3)
        if paragraph.style == .checklist {
            var todo = ProtobufWriter()
            todo.write(uuid(), field: 1)
            todo.write(paragraph.checked ? 1 : 0, field: 2)
            writer.write(todo.data, field: 5)
        }
        writer.write(uuid(), field: 9)
        return writer.data
    }

    private static func uuid() -> Data {
        withUnsafeBytes(of: UUID().uuid) { Data($0) }
    }
}

struct ProtobufWriter {
    private(set) var data = Data()

    mutating func write(_ value: UInt64, field: UInt64) {
        appendVarint(field << 3)
        appendVarint(value)
    }

    mutating func write(_ bytes: Data, field: UInt64) {
        appendVarint(field << 3 | 2)
        appendVarint(UInt64(bytes.count))
        data.append(bytes)
    }

    private mutating func appendVarint(_ value: UInt64) {
        var rest = value
        while rest > 0x7f {
            data.append(UInt8(rest & 0x7f) | 0x80)
            rest >>= 7
        }
        data.append(UInt8(rest))
    }
}

@objc(OvernotesPasteboardData)
private final class PasteboardData: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    private let data: Data

    init(_ data: Data) { self.data = data }
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) { coder.encode(data as NSData, forKey: "attributedStringData") }
}
