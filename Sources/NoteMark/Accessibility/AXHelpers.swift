import ApplicationServices
import AppKit
import Foundation

enum AXHelpers {
    static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        attributeResult(name, of: element).value
    }

    static func attributeResult(_ name: String, of element: AXUIElement) -> (value: CFTypeRef?, error: AXError) {
        var result: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &result)
        return (error == .success ? result : nil, error)
    }

    static func range(_ value: CFTypeRef?) -> NSRange? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cfRange else { return nil }
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(axValue, .cfRange, &range), range.location >= 0, range.length >= 0 else {
            return nil
        }
        return NSRange(location: range.location, length: range.length)
    }

    static func selectedRange(of element: AXUIElement) -> NSRange? {
        let range = range(attribute(kAXSelectedTextRangeAttribute, of: element))
        if let range, range.length > 0 { return range }
        guard let markers = attribute("AXSelectedTextMarkerRange", of: element) else {
            return range
        }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, "AXRangeForTextMarkerRange" as CFString, markers, &result
        ) == .success else { return range }
        return Self.range(result) ?? range
    }

    static func selectionBounds(for range: NSRange, in element: AXUIElement) -> CGRect? {
        let bounds = bounds(for: range, in: element)
        if let bounds, !bounds.isEmpty { return bounds }
        guard range.length > 0, selectedRange(of: element) == range,
              let markers = attribute("AXSelectedTextMarkerRange", of: element) else { return bounds }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, "AXBoundsForTextMarkerRange" as CFString, markers, &result
        ) == .success, let result, CFGetTypeID(result) == AXValueGetTypeID() else { return bounds }
        var rect = CGRect.zero
        guard AXValueGetValue(result as! AXValue, .cgRect, &rect) else { return bounds }
        return rect
    }

    static func rect(of element: AXUIElement) -> CGRect? {
        guard let positionValue = attribute(kAXPositionAttribute, of: element),
              let sizeValue = attribute(kAXSizeAttribute, of: element),
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    static func containingWindowRect(of element: AXUIElement) -> CGRect? {
        var current = element
        for _ in 0..<12 {
            if let role = attribute(kAXRoleAttribute, of: current) as? String,
               role == kAXWindowRole {
                return rect(of: current)
            }
            guard let parent = attribute(kAXParentAttribute, of: current),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            current = parent as! AXUIElement
        }
        return nil
    }

    static func bounds(for range: NSRange, in element: AXUIElement) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &result
        ) == .success, let result, CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(result as! AXValue, .cgRect, &bounds) else { return nil }
        return bounds
    }

    static func setSelectedRange(_ range: NSRange, in element: AXUIElement) -> Bool {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &cfRange) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                            value) == .success
    }

    static func attributedString(for range: NSRange, in element: AXUIElement) -> NSAttributedString? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXAttributedStringForRangeParameterizedAttribute as CFString,
            parameter, &result
        ) == .success else { return nil }
        return result as? NSAttributedString
    }

    static func richText(for range: NSRange, in element: AXUIElement) -> NSAttributedString? {
        attributedString(for: range, in: element) ?? rtf(for: range, in: element)
    }

    static func rtf(for range: NSRange, in element: AXUIElement) -> NSAttributedString? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXRTFForRangeParameterizedAttribute as CFString,
            parameter, &result
        ) == .success, let data = result as? Data else { return nil }
        return NSAttributedString(rtf: data, documentAttributes: nil)
    }
}
