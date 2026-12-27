import ApplicationServices

extension AXUIElement {
    func value<Value>(_ attribute: String, as type: Value.Type = Value.self) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }

    func value<Value>(_ attribute: String, for parameter: CFTypeRef, as type: Value.Type = Value.self) -> Value? {
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(self, attribute as CFString, parameter, &value)
        guard result == .success else { return nil }
        return value as? Value
    }

    func range(_ attribute: String) -> Range<Int>? {
        value(attribute, as: AXValue.self)?.range
    }

    @discardableResult
    func set(_ attribute: String, to value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    @discardableResult
    func press() -> Bool {
        AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }

    var children: [AXUIElement] { value(kAXChildrenAttribute) ?? [] }
    var role: String? { value(kAXRoleAttribute) }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }
}

extension AXValue {
    var range: Range<Int>? {
        var range = CFRange()
        guard AXValueGetValue(self, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<range.location + range.length
    }

    var rect: CGRect? {
        var rect = CGRect.zero
        guard AXValueGetValue(self, .cgRect, &rect), !rect.isEmpty else { return nil }
        return rect
    }
}

extension Range<Int> {
    var axValue: AXValue {
        var range = CFRange(location: lowerBound, length: count)
        return AXValueCreate(.cfRange, &range)!
    }
}
