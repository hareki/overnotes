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
    private static let entrance: TimeInterval = 0.18

    /// Whether the panel fades in and out and grows into place.
    private var isAnimated = false {
        // AppKit fades out on `orderOut`. Its own ways to appear are barely visible or
        // far too much for a small panel.
        didSet { animationBehavior = isAnimated ? .utilityWindow : .none }
    }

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

    /// Shows the panel, or shows it again after `fade(to: 0)`.
    func appear(animated: Bool) {
        isAnimated = animated
        fade(to: animated ? 0 : 1, over: 0)
        if takesKeyFocus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        guard animated else { return }
        fade(to: 1, over: Self.entrance)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { grow() }
    }

    /// Replaces a fade in progress, which assigning `alphaValue` would not. Takes no
    /// time when animations are off.
    func fade(to alpha: CGFloat, over duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = isAnimated ? duration : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = alpha
        }
    }

    private func grow() {
        guard let layer = contentView?.layer else { return }
        // View layers are anchored in a corner, so move the center there and back.
        let center = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
        var start = CATransform3DMakeTranslation(center.x, center.y, 0)
        start = CATransform3DScale(start, 0.95, 0.95, 1)
        start = CATransform3DTranslate(start, -center.x, -center.y, 0)

        let growth = CABasicAnimation(keyPath: "transform")
        growth.fromValue = start
        growth.toValue = CATransform3DIdentity
        growth.duration = Self.entrance
        growth.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(growth, forKey: "grow")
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
