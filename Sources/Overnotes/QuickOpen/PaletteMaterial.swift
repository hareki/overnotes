import SwiftUI

/// The background of Raycast's window, which Tinycast has too: AppKit's popover material
/// under a layer of black or white.
struct PaletteMaterial: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        PopoverMaterial().overlay((colorScheme == .dark ? Color.black : .white).opacity(0.4))
    }
}

private struct PopoverMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
