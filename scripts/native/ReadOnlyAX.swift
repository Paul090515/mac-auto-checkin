import AppKit
import ApplicationServices

struct Stop: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

func attr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func element(_ value: CFTypeRef?) -> AXUIElement? {
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func isPressable(_ e: AXUIElement) -> Bool {
    if attr(e, "AXEnabled") as? Bool == false { return false }
    var actions: CFArray?
    guard AXUIElementCopyActionNames(e, &actions) == .success else { return false }
    return (actions as? [String])?.contains("AXPress") == true
}

func frame(_ e: AXUIElement) -> CGRect? {
    guard let p = attr(e,"AXPosition"), let s = attr(e,"AXSize"),
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
          AXValueGetValue(s as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
    return CGRect(origin: origin, size: size)
}
