import OvernotesCore
import SwiftUI
import UniformTypeIdentifiers

/// The text of a note with the look it has in Notes. Sizes and distances are the ones Notes
/// has at its default zoom.
struct NoteBodyView: View {
    let noteBody: NoteBody

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(noteBody.paragraphs.enumerated(), id: \.offset) { ParagraphView(paragraph: $1) }
        }
        // On glass, system colors become brighter, and an orange highlight looks yellow.
        .environment(\.backgroundMaterial, nil)
    }
}

private struct ParagraphView: View {
    /// How far a level of indentation moves the text, which leaves room for a list marker.
    private static let indentation: CGFloat = 23
    private static let quoteIndentation: CGFloat = 10
    private static let bullets = ["●", "○", "◆", "◇", "■", "□", "▲", "△"]

    let paragraph: NoteBody.Paragraph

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
        .padding(.top, spacing.above)
        .padding(.bottom, spacing.below)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment.horizontal, vertical: .center))
        .padding(.leading, CGFloat(paragraph.indent) * Self.indentation)
        .padding(.leading, CGFloat(paragraph.quoteLevel) * Self.quoteIndentation)
        .overlay(alignment: .leading) { quoteBars }
    }

    @ViewBuilder private var text: some View {
        // An empty paragraph is as tall as one with text.
        let text = (paragraph.spans.isEmpty ? Text(" ") : paragraph.text)
            .font(Font(NSFont.inNotes(for: paragraph.style)))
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
            text
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.667, opacity: 0.25), in: .rect(cornerRadius: 5))
                .padding(.vertical, 5)
        } else {
            text
        }
    }

    @ViewBuilder private var marker: some View {
        switch paragraph.style {
        case .bulleted:
            Text(Self.bullets[paragraph.indent % Self.bullets.count])
                .font(.custom("Menlo", fixedSize: 9))
                .baselineOffset(2)
                .frame(width: Self.indentation)
                .accessibilityLabel("Bullet")
        case .dashed: Text("–").frame(width: Self.indentation)
        case .numbered:
            // The number takes the size of the text, but not its font.
            Text("\(paragraph.number ?? 1).")
                .font(.system(size: paragraph.spans.first?.customFont?.size ?? paragraph.style.fontSize))
                .monospacedDigit()
                .fixedSize()
                .padding(.trailing, 3)
                .frame(minWidth: Self.indentation, alignment: .trailing)
        case .checklist:
            // The circle is taller than a line of text and must not push the lines apart.
            Text(" ")
                .accessibilityHidden(true)
                .frame(width: Self.indentation)
                .overlay(alignment: .leading) {
                    Image(systemName: paragraph.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16.5, weight: .light))
                        .foregroundStyle(paragraph.isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
        case .title, .heading, .subheading, .body, .monostyled: EmptyView()
        }
    }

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
        case .checklist: (3, 3, 0)
        case .subheading, .body, .monostyled, .bulleted, .dashed, .numbered: (1, 0, 1)
        }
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
private struct HighlightAttribute: TextAttribute {
    let highlight: StyledRun.Highlight
}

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
            let highlight = run[HighlightAttribute.self]?.highlight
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
        switch type {
        case "com.apple.notes.table": return ("Table", "tablecells")
        case "com.apple.notes.gallery", "com.apple.paper.doc.scan": return ("Scan", "document.viewfinder")
        case "com.apple.paper", "com.apple.drawing", "com.apple.drawing.2": return ("Drawing", "scribble")
        default: break
        }
        let type = UTType(type)
        let known: [(UTType, String, String)] = [
            (.image, "Image", "photo"), (.movie, "Video", "video"), (.audio, "Audio", "waveform"),
            (.pdf, "PDF", "text.document"), (.url, "Link", "link"),
        ]
        guard let (_, name, symbol) = known.first(where: { type?.conforms(to: $0.0) == true })
        else { return ("Attachment", "paperclip") }
        return (name, symbol)
    }
}

extension Font {
    static let noteTitle = Font(NSFont.inNotes(for: .title, traits: .bold))
}

extension NSFont {
    /// The font that Notes gives a style. A size or a name picked by hand takes its place,
    /// unless this Mac does not have the font.
    fileprivate static func inNotes(
        for style: NoteBody.Paragraph.Style, size: CGFloat? = nil, name: String? = nil,
        traits: NSFontDescriptor.SymbolicTraits = []
    ) -> NSFont {
        let size = size ?? style.fontSize
        let font = name.flatMap { NSFont(name: $0, size: size) }
            ?? (style == .monostyled ? .monospacedSystemFont(ofSize: size, weight: .regular) : singleStoreyA(size: size))
        let descriptor = font.fontDescriptor
        return NSFont(descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(traits)), size: size) ?? font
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

extension NoteBody.Paragraph.Style {
    fileprivate var fontSize: CGFloat {
        switch self {
        case .title: 20
        case .heading: 16
        case .subheading, .body, .bulleted, .dashed, .numbered, .checklist: 13
        case .monostyled: 12
        }
    }
}

extension NoteBody.Paragraph {
    fileprivate var text: Text {
        let parts = spans.map { span in
            var text = Text(span.attributedText(in: style))
            // Notes puts its icon in front of the title of another note.
            if span.isNoteLink { text = Text("\(span.noteIcon(in: style))\(text)") }
            return span.run.highlight.map { text.customAttribute(HighlightAttribute(highlight: $0)) } ?? text
        }
        return Text(joining: parts[...])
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
    fileprivate func attributedText(in style: NoteBody.Paragraph.Style) -> AttributedString {
        var text = AttributedString(run.text)
        text.font = font(in: style)
        if superscript != 0 { text.baselineOffset = CGFloat(superscript) * size(in: style) * 0.4 }
        if run.underline || run.link != nil || isNoteLink { text.underlineStyle = .single }
        if run.strikethrough { text.strikethroughStyle = .single }
        text.link = run.link
        text.foregroundColor = color
        return text
    }

    fileprivate func noteIcon(in style: NoteBody.Paragraph.Style) -> Text {
        Text("\(Image(systemName: "note.text")) ").font(font(in: style)).foregroundStyle(color ?? .accentColor)
    }

    private func font(in style: NoteBody.Paragraph.Style) -> Font {
        var traits: NSFontDescriptor.SymbolicTraits = []
        if run.bold { traits.insert(.bold) }
        if run.italic { traits.insert(.italic) }
        let scale = superscript == 0 ? 1 : 0.83
        return Font(NSFont.inNotes(for: style, size: size(in: style) * scale, name: customFont?.name, traits: traits))
    }

    private func size(in style: NoteBody.Paragraph.Style) -> CGFloat { customFont?.size ?? style.fontSize }

    /// The color of a highlight wins over that of a link, and both win over one picked by hand.
    private var color: Color? {
        if let highlight = run.highlight { return highlight.color }
        return run.link == nil ? tint?.color : .accentColor
    }
}

extension NoteBody.Span.Tint {
    /// Leaves out grays. They mostly come from text pasted out of a light window
    /// and would be hard to read in a dark one.
    fileprivate var color: Color? {
        switch self {
        case .accent: return .accentColor
        case .rgb(let red, let green, let blue):
            guard max(red, green, blue) - min(red, green, blue) > 0.1 else { return nil }
            return Color(red: red, green: green, blue: blue)
        }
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
