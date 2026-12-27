import AppKit
import SwiftUI

/// SDK 27 turned `@State` into a macro whose plugin ships only with Xcode. The
/// property wrapper behind it still works.
typealias ViewState = SwiftUI.State

/// A borderless panel for Liquid Glass content that floats above Notes and leaves
/// Notes the active app.
///
/// Glass draws its own shadow, so pad the content to give it room. Clicks on the
/// transparent padding reach the window below, unless `ignoresMouseEvents` is ever
/// assigned.
final class GlassPanel: NSPanel {
    private let takesKeyFocus: Bool

    init(takesKeyFocus: Bool, content: some View) {
        self.takesKeyFocus = takesKeyFocus
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        contentView = FirstMouseHostingView(rootView: content)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    override var canBecomeKey: Bool { takesKeyFocus }
    override var canBecomeMain: Bool { false }

    /// A private NSWindow property. Without it, glass looks inactive whenever
    /// another app is frontmost, which is always the case here.
    @objc(hasKeyAppearance) dynamic var drawsAsKeyWindow: Bool { true }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
