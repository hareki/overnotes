import OvernotesCore
import SwiftUI
import UniformTypeIdentifiers

/// The text of a note with the look it has in Notes. Sizes and distances are the ones Notes
/// has at its default zoom. As in Notes, `zoom` enlarges text and lists, but no other distance.
struct NoteBodyView: View {
    let noteBody: NoteBody
    let zoom: CGFloat

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(noteBody.paragraphs.enumerated(), id: \.offset) { ParagraphView(paragraph: $1, zoom: zoom) }
        }
        .font(.system(size: NoteBody.Paragraph.Style.body.fontSize * zoom))
    }
}

private struct ParagraphView: View {
    private static let quoteIndentation: CGFloat = 10
    private static let bullets = ["●", "○", "◆", "◇", "■", "□", "▲", "△"]

    let paragraph: NoteBody.Paragraph
    let zoom: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            marker
            VStack(alignment: alignment.horizontal, spacing: 6) {
                if !paragraph.spans.isEmpty || paragraph.attachments.isEmpty {
                    text
                }
                ForEach(paragraph.attachments.enumerated(), id: \.offset) { AttachmentView(type: $1) }
            }
        }
        .padding(.top, paragraph.joinsPrevious ? 0 : spacing.above)
        .padding(.bottom, spacing.below)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment.horizontal, vertical: .center))
        .padding(.leading, CGFloat(paragraph.indent) * indentation)
        .padding(.leading, CGFloat(paragraph.quoteLevel) * Self.quoteIndentation)
        .overlay(alignment: .leading) { quoteBars }
    }

    @ViewBuilder private var text: some View {
        let spans = paragraph.spans.map { $0.text(in: paragraph.style, zoom: zoom) }
        // An empty paragraph is as tall as one with text.
        let text = (spans.isEmpty ? Text(" ") : Text(joining: spans[...]))
            .font(.inNotes(for: paragraph.style, zoom: zoom))
            .lineSpacing(spacing.lines)
            .multilineTextAlignment(alignment.text)
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { geometry in
                    ForEach(layouts.enumerated(), id: \.offset) { _, text in
                        let origin = geometry[text.origin]
                        HighlightShapes(layout: text.layout).offset(x: origin.x, y: origin.y)
                    }
                }
            }
        if paragraph.style == .monostyled {
            // Only the ends of a block have room around them and round corners.
            let top: CGFloat = paragraph.joinsPrevious ? 0 : 5, bottom: CGFloat = paragraph.joinsNext ? 0 : 5
            text
                .padding(.horizontal, 10)
                // As far from the line above as the lines within a paragraph are from each other.
                .padding(.top, paragraph.joinsPrevious ? max(0, spacing.lines) : top)
                .padding(.bottom, bottom)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color(white: 0.667, opacity: 0.25),
                    in: .rect(
                        topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
                        topTrailingRadius: top))
                .padding(.top, top)
                .padding(.bottom, bottom)
        } else {
            text
        }
    }

    @ViewBuilder private var marker: some View {
        switch paragraph.style {
        case .bulleted:
            Text(Self.bullets[paragraph.indent % Self.bullets.count])
                .font(.custom("Menlo", fixedSize: (9 * zoom).rounded()))
                .baselineOffset(2)
                .frame(width: indentation)
                .accessibilityLabel("Bullet")
        case .dashed: Text("–").frame(width: indentation)
        case .numbered:
            // The number takes the size of the text, but not its font.
            Text("\(paragraph.number ?? 1).")
                .font(.system(size: (paragraph.spans.first?.run.fontSize ?? paragraph.style.fontSize) * zoom))
                .monospacedDigit()
                .fixedSize()
                .padding(.trailing, 3)
                .frame(minWidth: indentation, alignment: .trailing)
        case .checklist:
            // The circle is taller than a line of text and must not push the lines apart.
            Text(" ")
                .accessibilityHidden(true)
                .frame(width: indentation)
                .overlay(alignment: .leading) {
                    Image(systemName: paragraph.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16.5 * zoom, weight: .light))
                        .foregroundStyle(paragraph.isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
        case .title, .heading, .subheading, .body, .monostyled: EmptyView()
        }
    }

    /// How far a level of indentation moves the text, which leaves room for a list marker.
    private var indentation: CGFloat { 23 * zoom }

    private var quoteBars: some View {
        HStack(spacing: 0) {
            ForEach(0..<paragraph.quoteLevel, id: \.self) { _ in
                Rectangle().fill(.tertiary).frame(width: 3).frame(width: Self.quoteIndentation, alignment: .leading)
            }
        }
        .padding(.leading, 3)
    }

    private var spacing: (above: CGFloat, below: CGFloat, lines: CGFloat) {
        switch paragraph.style {
        case .title: (0, 0, 0)
        case .heading: (0, 1, 0)
        case .checklist: (3 * zoom, 3 * zoom, 0)
        case .subheading, .body, .monostyled, .bulleted, .dashed, .numbered: (1 - surplus, 0, 1 - surplus)
        }
    }

    /// How much taller a line is than in Notes, which rounds both parts of its height to the
    /// nearest point where SwiftUI rounds them up.
    private var surplus: CGFloat {
        let font = NSFont.systemFont(ofSize: paragraph.style.fontSize * zoom)
        return [font.ascender, -font.descender].map { $0.rounded(.up) - $0.rounded() }.reduce(0, +)
    }

    private var alignment: (horizontal: HorizontalAlignment, text: TextAlignment) {
        switch paragraph.alignment {
        case .natural, .justified: (.leading, .leading)
        case .center: (.center, .center)
        case .right: (.trailing, .trailing)
        }
    }
}

/// Marks text as highlighted for `HighlightShapes`.
extension StyledRun.Highlight: TextAttribute {}

/// One rounded shape for each line of a highlight, also where its text changes style. It goes
/// behind the text, because a `TextRenderer` loses the underline of superscript.
private struct HighlightShapes: View {
    let layout: Text.Layout

    var body: some View {
        ForEach(layout.flatMap(shapes).enumerated(), id: \.offset) { _, shape in
            RoundedRectangle(cornerRadius: 4)
                .fill(shape.highlight.color.opacity(0.15))
                .frame(width: shape.bounds.width + 4, height: shape.bounds.height)
                .offset(x: shape.bounds.minX - 2, y: shape.bounds.minY)
        }
    }

    private func shapes(in line: Text.Layout.Line) -> [(highlight: StyledRun.Highlight, bounds: CGRect)] {
        var shapes: [(highlight: StyledRun.Highlight, bounds: CGRect)] = []
        var previous: StyledRun.Highlight?
        for run in line {
            let highlight = run[StyledRun.Highlight.self]
            let bounds = run.typographicBounds.rect
            if let highlight {
                if highlight == previous {
                    shapes[shapes.count - 1].bounds = shapes[shapes.count - 1].bounds.union(bounds)
                } else {
                    shapes.append((highlight, bounds))
                }
            }
            previous = highlight
        }
        return shapes
    }
}

/// Stands in for what the preview leaves to Notes.
private struct AttachmentView: View {
    let type: String

    var body: some View {
        if type == NoteBody.divider {
            Rectangle().frame(height: 1.5).padding(.vertical, 23)
        } else {
            let (name, symbol) = description
            Label(name, systemImage: symbol)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
        }
    }

    private var description: (name: String, symbol: String) {
        let contentType = UTType(type)
        func conforms(to other: UTType) -> Bool { contentType?.conforms(to: other) == true }
        return switch type {
        case "com.apple.notes.table": ("Table", "tablecells")
        case "com.apple.notes.gallery", "com.apple.paper.doc.scan": ("Scan", "document.viewfinder")
        case "com.apple.paper", "com.apple.drawing", "com.apple.drawing.2": ("Drawing", "scribble")
        case _ where conforms(to: .image): ("Image", "photo")
        case _ where conforms(to: .movie): ("Video", "video")
        case _ where conforms(to: .audio): ("Audio", "waveform")
        case _ where conforms(to: .pdf): ("PDF", "text.document")
        case _ where conforms(to: .url): ("Link", "link")
        default: ("Attachment", "paperclip")
        }
    }
}

extension Font {
    static func noteTitle(zoom: CGFloat) -> Font { inNotes(for: .title, zoom: zoom, traits: .bold) }

    /// The font that Notes gives a style. A size or a name picked by hand takes its place,
    /// unless this Mac does not have the font.
    fileprivate static func inNotes(
        for style: NoteBody.Paragraph.Style, size: CGFloat? = nil, name: String? = nil, zoom: CGFloat,
        traits: NSFontDescriptor.SymbolicTraits = []
    ) -> Font {
        let size = (size ?? style.fontSize) * zoom
        let font = name.flatMap { NSFont(name: $0, size: size) }
            ?? (style == .monostyled ? .monospacedSystemFont(ofSize: size, weight: .regular) : singleStoreyA(size: size))
        let traits = font.fontDescriptor.symbolicTraits.union(traits)
        return Font(NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: size) ?? font)
    }

    /// The system font with the simpler shape of the letter a.
    private static func singleStoreyA(size: CGFloat) -> NSFont {
        let font = NSFont.systemFont(ofSize: size)
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kStylisticAlternativesType,
            .selectorIdentifier: kStylisticAltSevenOnSelector,
        ]]])
        return NSFont(descriptor: descriptor, size: size) ?? font
    }
}

extension Text {
    /// Joins halves, because a single interpolation of very many texts comes out empty.
    fileprivate init(joining parts: ArraySlice<Text>) {
        if parts.count > 1 {
            let middle = parts.startIndex + parts.count / 2
            self = Text("\(Text(joining: parts[..<middle]))\(Text(joining: parts[middle...]))")
        } else {
            self = parts.first ?? Text(verbatim: "")
        }
    }
}

extension NoteBody.Span {
    fileprivate func text(in style: NoteBody.Paragraph.Style, zoom: CGFloat) -> Text {
        let font = font(in: style, zoom: zoom)
        var attributed = AttributedString(run.text)
        attributed.font = font
        if run.superscript != 0 { attributed.baselineOffset = CGFloat(run.superscript) * size(in: style) * 0.4 * zoom }
        if run.underline || run.link != nil || reference == .note { attributed.underlineStyle = .single }
        if run.strikethrough { attributed.strikethroughStyle = .single }
        attributed.link = run.link
        attributed.foregroundColor = color

        var text = Text(attributed)
        // Notes puts its icon in front of the title of another note.
        if reference == .note {
            text = Text("\(Image(systemName: "note.text")) \(text)").font(font).foregroundStyle(color ?? .accentColor)
        }
        return run.highlight.map { text.customAttribute($0) } ?? text
    }

    private func font(in style: NoteBody.Paragraph.Style, zoom: CGFloat) -> Font {
        var traits: NSFontDescriptor.SymbolicTraits = []
        if run.bold { traits.insert(.bold) }
        if run.italic { traits.insert(.italic) }
        return .inNotes(for: style, size: size(in: style) * run.fontScale, name: run.fontName, zoom: zoom, traits: traits)
    }

    private func size(in style: NoteBody.Paragraph.Style) -> CGFloat { run.fontSize ?? style.fontSize }

    /// The color of a highlight wins over that of a link, and both win over one picked by hand.
    private var color: Color? {
        if let highlight = run.highlight { return highlight.color }
        return run.link == nil && reference == nil ? run.tint?.color : .accentColor
    }
}

extension StyledRun.Tint {
    /// Leaves out grays. They mostly come from text pasted out of a light window
    /// and would be hard to read in a dark one.
    fileprivate var color: Color? {
        isGray ? nil : Color(red: red, green: green, blue: blue)
    }
}

extension StyledRun.Highlight {
    fileprivate var color: Color {
        switch self {
        case .purple: .purple
        case .pink: .pink
        case .orange: .orange
        case .mint: .mint
        case .blue: .blue
        }
    }
}
