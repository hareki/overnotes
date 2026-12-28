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

    package func range(_ attribute: String) -> Range<Int>? {
        value(attribute, as: AXValue.self)?.range
    }

    @discardableResult
    package func set(_ attribute: String, to value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    package func press() -> Bool {
        AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }

    package var children: [AXUIElement] { value(kAXChildrenAttribute) ?? [] }
    package var role: String? { value(kAXRoleAttribute) }
    package var focusedWindow: AXUIElement? { value(kAXFocusedWindowAttribute) }
    package var frame: NSRect? { value("AXFrame", as: AXValue.self)?.rect }

    package var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }

    package static func cast(_ value: Any) -> AXUIElement? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        return (object as! AXUIElement)
    }
}

extension AXValue {
    package var range: Range<Int>? {
        var range = CFRange()
        guard AXValueGetValue(self, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<range.location + range.length
    }

    /// On screen, as AppKit measures it: from the bottom left of the main display.
    /// Accessibility measures from its top left.
    package var rect: NSRect? {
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
