import SwiftUI

/// The background of Tinycast's palette: Liquid Glass with a strong tint, in Raycast's black.
struct PaletteMaterial: View {
    @Environment(\.colorScheme) private var colorScheme

    /// Not an exact gray: macOS draws a tint without any hue far darker than asked.
    private static let black = Color(red: 10 / 255, green: 10 / 255, blue: 11 / 255)

    var body: some View {
        let tint = colorScheme == .dark ? Self.black : .white
        Color.clear.glassEffect(.regular.tint(tint.opacity(0.7)), in: Rectangle())
    }
}
