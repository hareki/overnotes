import AppKit
import SwiftUI

/// SDK 27 turned `@State` into a macro whose plugin ships only with Xcode. The
/// property wrapper behind it still works.
typealias ViewState = SwiftUI.State

/// A panel without a frame of its own that floats above Notes and leaves Notes the active
/// app. It comes and goes the way Spotlight does.
///
/// Clicks on the transparent margin around the content reach the window below, unless
/// `ignoresMouseEvents` is ever assigned.
final class FloatingPanel: NSPanel {
    /// The size that the content comes from and leaves for, relative to its own.
    struct Stretch {
        let width: CGFloat
        let height: CGFloat
        /// Of the spring on the way in. The height always bounces by 0.32.
        let widthBounce: CGFloat

        /// Spotlight before it has results.
        static let bar = Stretch(width: 1.12, height: 0.95, widthBounce: 0.41)
        /// Spotlight with results.
        static let sheet = Stretch(width: 1.12, height: 1.12, widthBounce: 0.32)
    }

    /// Turns false when the panel starts to leave, a moment before `isVisible` does.
    private(set) var isPresented = false

    private let takesKeyFocus: Bool
    private let stretch: Stretch
    /// Room around the content for the stretch, and for the shadow that glass draws.
    private let margin: CGFloat
    private let preferences: Preferences

    /// - Parameter castsShadow: Whether the window draws a shadow, which Liquid Glass does itself
    ///   unless it is clipped.
    init(
        takesKeyFocus: Bool, castsShadow: Bool, stretch: Stretch, margin: CGFloat, preferences: Preferences,
        content: some View
    ) {
        self.takesKeyFocus = takesKeyFocus
        self.stretch = stretch
        self.margin = margin
        self.preferences = preferences
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        if castsShadow {
            // Only windows with a title bar get the deep shadow. The bar is hidden and lies in the margin.
            styleMask.formUnion([.titled, .fullSizeContentView])
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
        }
        let hostingView = FirstMouseHostingView(rootView: content.padding(margin))
        // The title bar would push the content down.
        hostingView.safeAreaRegions = []
        contentView = hostingView
        isOpaque = false
        backgroundColor = .clear
        alphaValue = 0
        hasShadow = castsShadow
        level = .floating
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    /// How large the content is, without the margin.
    var contentSize: NSSize {
        let size = contentView!.fittingSize
        return NSSize(width: size.width - 2 * margin, height: size.height - 2 * margin)
    }

    /// Puts the content at `frame` on screen.
    func place(at frame: NSRect, display: Bool) {
        setFrame(frame.insetBy(dx: -margin, dy: -margin), display: display)
    }

    func appear() {
        isPresented = true
        // Left over from the last time. Nothing is blurred on the way in.
        if Self.canBlur { setValue(0, forKey: Self.blurRadius) }
        if takesKeyFocus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        // Draws the content first, which would otherwise take up the start of the fade.
        CATransaction.flush()
        transition()
    }

    /// Gives the keyboard back at once, and leaves the screen after it dissolved.
    /// - Parameter atOnce: Without the animation.
    func disappear(atOnce: Bool = false) {
        // Not meant to be called, but Spotlight does it too, and `orderOut` comes later.
        if isKeyWindow { resignKey() }
        isPresented = false
        transition(atOnce: atOnce) { [self] in
            // It may have been called back in the meantime.
            if !isPresented { orderOut(nil) }
        }
    }

    /// Only looks closed: the panel keeps the keyboard until it disappears.
    func dissolve() {
        isPresented = false
        transition()
    }

    // MARK: Motion

    private static let stretching = "stretching"
    /// A private NSWindow property.
    private static let blurRadius = "contentBlurRadius"
    private static let canBlur = instancesRespond(to: Selector(("_setContentBlurRadius:")))

    /// Moves as Spotlight does, with the same springs. Unlike Spotlight, it goes on from
    /// where it is when it interrupts the opposite transition.
    private func transition(atOnce: Bool = false, completion: @escaping @MainActor @Sendable () -> Void = {}) {
        let animated = !atOnce && preferences.showsAnimations
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated { stretchContent() } else { contentView?.layer?.removeAnimation(forKey: Self.stretching) }

        let fade = CASpringAnimation(perceptualDuration: 0.28, bounce: 0.41)
        let blur = CASpringAnimation(perceptualDuration: 0.51, bounce: 0.05)
        // When the fade first arrives. It only swings around its target after that.
        fade.duration = 0.1215
        blur.duration = fade.duration
        animations = animated ? ["alphaValue": fade, Self.blurRadius: blur] : [:]
        // Unlike plain assignments, the animator replaces a transition in progress.
        NSAnimationContext.runAnimationGroup { context in
            if !animated { context.duration = 0 }
            animator().alphaValue = isPresented ? 1 : 0
            if Self.canBlur { animator().setValue(isPresented ? 0 : 25, forKey: Self.blurRadius) }
        } completionHandler: {
            MainActor.assumeIsolated(completion)
        }
    }

    private func stretchContent() {
        guard let layer = contentView?.layer else { return }
        let current = layer.animation(forKey: Self.stretching) == nil ? nil : layer.presentation()

        func springs(_ axis: String, scale: CGFloat, length: CGFloat, bounce: CGFloat) -> [CASpringAnimation] {
            // View layers are anchored in a corner, so the center has to be moved back.
            [("scale", scale, 1), ("translation", (1 - scale) * length / 2, 0)].map { property, stretched, normal in
                let spring = isPresented
                    ? CASpringAnimation(perceptualDuration: 0.28, bounce: bounce)
                    : CASpringAnimation(perceptualDuration: 0.45, bounce: 0.05)
                let path = "transform.\(property).\(axis)"
                spring.keyPath = path
                spring.fromValue = current?.value(forKeyPath: path) ?? (isPresented ? stretched : normal)
                spring.toValue = isPresented ? normal : stretched
                return spring
            }
        }

        let springs = springs("x", scale: stretch.width, length: layer.bounds.width, bounce: stretch.widthBounce)
            + springs("y", scale: stretch.height, length: layer.bounds.height, bounce: 0.32)
        let group = CAAnimationGroup()
        group.animations = springs
        group.duration = springs.map(\.duration).max()!
        layer.add(group, forKey: Self.stretching)
    }

    override var canBecomeKey: Bool { takesKeyFocus }
    override var canBecomeMain: Bool { false }

    /// AppKit would push the transparent padding below the menu bar, and the content with it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// A private NSWindow property. Without it, glass looks inactive whenever
    /// another app is frontmost, which is always the case here.
    @objc(hasKeyAppearance) dynamic var drawsAsKeyWindow: Bool { true }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
