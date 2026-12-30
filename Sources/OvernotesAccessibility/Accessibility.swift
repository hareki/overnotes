import AppKit
import ApplicationServices

extension AXUIElement {
    package func value<Value>(_ attribute: String, as type: Value.Type = Value.self) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }

    package func value<Value>(_ attribute: String, for parameter: CFTypeRef, as type: Value.Type = Value.self) -> Value? {
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(self, attribute as CFString, parameter, &value)
        guard result == .success else { return nil }
        return value as? Value
    }

    func range(_ attribute: String) -> Range<Int>? {
        value(attribute, as: AXValue.self)?.range
    }

    @discardableResult
    package func set(_ attribute: String, to value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    /// False if there is nothing to press. Without an answer in time, the press still arrives.
    package func press() -> Bool {
        [.success, .cannotComplete].contains(AXUIElementPerformAction(self, kAXPressAction as CFString))
    }

    /// Sets how many seconds to wait for each answer, for this element only. macOS waits for
    /// several.
    package func limitWaiting(to seconds: Float) { AXUIElementSetMessagingTimeout(self, seconds) }

    /// The same for every element that has no limit of its own.
    package static func limitWaiting(to seconds: Float) {
        AXUIElementCreateSystemWide().limitWaiting(to: seconds)
    }

    package var children: [AXUIElement] { value(kAXChildrenAttribute) ?? [] }
    package var role: String? { value(kAXRoleAttribute) }
    package var title: String? { value(kAXTitleAttribute) }
    package var parent: AXUIElement? { value(kAXParentAttribute) }
    package var focusedWindow: AXUIElement? { value(kAXFocusedWindowAttribute) }
    var focusedPasswordField: AXUIElement? {
        let focused: AXUIElement? = value(kAXFocusedUIElementAttribute)
        return focused?.value(kAXSubroleAttribute) == kAXSecureTextFieldSubrole ? focused : nil
    }
    package var frame: NSRect? { value("AXFrame", as: AXValue.self)?.rect }
    package var menuBar: AXUIElement? { value(kAXMenuBarAttribute) }

    /// The items below a title in the menu bar or an item with a submenu. The menu between
    /// them is an element of its own.
    package var menuItems: [AXUIElement] {
        children.flatMap { $0.role == kAXMenuRole ? $0.children : [$0] }
    }

    /// The item that a path of titles leads to from the menu bar.
    package func menuItem(at path: [String]) -> AXUIElement? {
        path.reduce(menuBar) { parent, title in
            parent?.menuItems.first { $0.title == title }
        }
    }

    package var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }

    /// The first match in this element and what it contains, down to `depth` levels.
    /// - Parameters:
    ///   - roles: Elements not worth looking into. Lists can be long.
    ///   - match: Gets an element and its role.
    package func firstDescendant<Match>(
        depth: Int, notInside roles: Set<String>, where match: (AXUIElement, String?) -> Match?
    ) -> Match? {
        let role = role
        if let found = match(self, role) { return found }
        guard depth > 0, !roles.contains(role ?? "") else { return nil }
        for child in children {
            if let found = child.firstDescendant(depth: depth - 1, notInside: roles, where: match) { return found }
        }
        return nil
    }

    static func cast(_ value: Any) -> AXUIElement? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        return (object as! AXUIElement)
    }
}

extension AXValue {
    var range: Range<Int>? {
        var range = CFRange()
        guard AXValueGetValue(self, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<range.location + range.length
    }

    /// On screen, as AppKit measures it: from the bottom left of the main display.
    /// Accessibility measures from its top left.
    var rect: NSRect? {
        var rect = NSRect.zero
        guard AXValueGetValue(self, .cgRect, &rect), !rect.isEmpty else { return nil }
        rect.origin.y = (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY
        return rect
    }
}

extension Range<Int> {
    package var axValue: AXValue {
        var range = CFRange(location: lowerBound, length: count)
        return AXValueCreate(.cfRange, &range)!
    }
}
