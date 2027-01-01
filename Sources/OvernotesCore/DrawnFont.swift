import AppKit

/// What a run of text in a paragraph is drawn with. That is all that Notes tells, not whether
/// the font was picked by hand, comes with the style of the paragraph, or stands in for another
/// one that lacks the characters.
struct DrawnFont {
    let text: String
    /// The PostScript name.
    let name: String
    /// Without the scale of superscript, or nil if unknown.
    let size: Double?
    /// Whether this is the font that notes are set in, unless another one was picked.
    let isSystemFont: Bool
    /// The styles that the paragraph can have.
    let styles: [NoteBody.Paragraph.Style]

    /// The name without bold and italic, which are styles of their own.
    var face: (name: String, isBold: Bool, isItalic: Bool) {
        // The faces of the system font cannot be looked up. Their names start with a dot.
        guard !name.hasPrefix("."), let font = NSFont(name: name, size: 0) else {
            return (
                name, name.contains("Bold") || name.contains("Emphasized"),
                name.contains("Italic") || name.contains("Oblique")
            )
        }
        let both: CTFontSymbolicTraits = [.traitBold, .traitItalic]
        let traits = CTFontGetSymbolicTraits(font).intersection(both)
        guard let plain = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, [], both),
              let styled = CTFontCreateCopyWithSymbolicTraits(plain, 0, nil, traits, both),
              CTFontCopyPostScriptName(styled) as String == name
        // Not a weight that Bold leads to, so it stays in the name.
        else { return (name, traits.contains(.traitBold), traits.contains(.traitItalic)) }
        return (CTFontCopyPostScriptName(plain) as String, traits.contains(.traitBold), traits.contains(.traitItalic))
    }

    /// Whether this font surely does not stand in for another one. All fonts for text have the
    /// characters of ASCII.
    fileprivate var standsForItself: Bool {
        text.contains { $0.isASCII && !$0.isWhitespace } || (isSystemFont && text.isPartlyIn([Self.systemCharacters]))
    }

    /// Whether another font has to stand in for this one in all of `text`.
    fileprivate func lacks(_ text: String) -> Bool {
        var characters = isSystemFont ? [Self.systemCharacters] : []
        // RTF has the same name for the system font and Helvetica Neue, so this can be either.
        if !name.hasPrefix(".") {
            characters.append(NSFont(name: name, size: 0).map { CTFontCopyCharacterSet($0) as CharacterSet } ?? [])
        }
        return !text.isPartlyIn(characters)
    }

    private static let systemCharacters = CTFontCopyCharacterSet(NSFont.systemFont(ofSize: 0)) as CharacterSet

    /// Whether the font comes in a style. If so, macOS takes that where it stands in for one in
    /// that style.
    fileprivate func has(_ trait: CTFontSymbolicTraits) -> Bool {
        if name.hasPrefix(".") { return !name.contains("Emoji") }
        return NSFont(name: name, size: 0).flatMap { CTFontCreateCopyWithSymbolicTraits($0, 0, nil, trait, trait) } != nil
    }

    /// The sizes of its styles that make text this large, each at some zoom level.
    fileprivate var fits: Set<Fit> {
        Set(styles.compactMap { style in
            size.flatMap(style.zoom).map { Fit(fontSize: style.fontSize, zoom: $0) }
        })
    }

    fileprivate struct Fit: Hashable {
        let fontSize: Double
        let zoom: Double
    }
}

/// What was picked by hand of the font of a run. The name and size are nil if they were not.
struct PickedFont {
    var name: String?
    let size: Double?
    var isBold: Bool
    var isItalic: Bool
}

extension [DrawnFont] {
    /// - Precondition: These are the runs of a paragraph, in order.
    var picked: [PickedFont] {
        let own = zip(self, pickedSizes).map { font, size in
            let face = font.face
            return PickedFont(
                name: font.isSystemFont ? nil : face.name, size: size, isBold: face.isBold, isItalic: face.isItalic)
        }
        return zip(indices, origins).map { index, origin in
            var run = own[index]
            let original = own[origin], font = self[index]
            run.name = original.name
            if original.isBold, !font.has(.traitBold) { run.isBold = true }
            if original.isItalic, !font.has(.traitItalic) { run.isItalic = true }
            return run
        }
    }

    /// For each run, the one whose font it is in: another one if its own font only stands in.
    private var origins: [Int] {
        let certain = indices.filter { self[$0].standsForItself }
        var origins: [Int] = []
        for (index, font) in enumerated() {
            // The font before it comes first, as that is the one that typing goes on in.
            let around = font.standsForItself ? [] : origins.suffix(1) + certain.filter { $0 > index }
            origins.append(around.first { self[$0].lacks(font.text) } ?? index)
        }
        return origins
    }

    private var pickedSizes: [Double?] {
        let fits = map(\.fits)
        // One size at one zoom level has to explain them all. If none does, nothing tells which
        // of the sizes was picked.
        let shared = fits.filter { !$0.isEmpty }.reduce(nil) { $0?.intersection($1) ?? $1 }
        return zip(self, fits).map { font, fit in
            font.styles.isEmpty || (!fit.isEmpty && shared?.isEmpty == false) ? nil : font.size
        }
    }
}

extension NoteBody.Paragraph.Style {
    /// The zoom level at which text in this style is this large, or nil if it never is.
    func zoom(at size: Double) -> Double? {
        let levels: [Double] = [0.5, 0.75, 5 / 6, 1, 7 / 6, 1.25, 1.5, 5 / 3, 1.75, 2, 2.5, 3]
        return levels.first { abs($0 * fontSize - size) < 0.01 }
    }
}

extension String {
    /// Whether all these fonts have some character of the text.
    fileprivate func isPartlyIn(_ fonts: [CharacterSet]) -> Bool {
        contains { character in
            // Fonts can have a letter but not its accent, which matters if the two are apart.
            // RTF does not tell whether they are.
            let text = String(character)
            let scalars = text.precomposedStringWithCanonicalMapping.unicodeScalars
                + text.decomposedStringWithCanonicalMapping.unicodeScalars
            // U+FE0F asks for an emoji.
            return !character.isWhitespace && !scalars.contains("\u{FE0F}")
                && scalars.allSatisfy { scalar in fonts.allSatisfy { $0.contains(scalar) } }
        }
    }
}
