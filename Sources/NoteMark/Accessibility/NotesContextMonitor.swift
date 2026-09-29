import ApplicationServices
import AppKit
import Foundation

enum NotesContextStatus {
    case inactive
    case notEditing
    case editing(EditingContext)
}

struct NotesContextMonitor {
    func snapshot() -> NotesContextStatus {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Notes",
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return .inactive
        }

        let app = AXUIElementCreateApplication(pid)
        guard let focusedValue = AXHelpers.attribute(kAXFocusedUIElementAttribute, of: app),
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
            return .notEditing
        }
        let focused = focusedValue as! AXUIElement
        guard
              let role = AXHelpers.attribute(kAXRoleAttribute, of: focused) as? String,
              role == kAXTextAreaRole || role == kAXTextFieldRole,
              let value = AXHelpers.attribute(kAXValueAttribute, of: focused) as? String,
              let selectedRange = AXHelpers.range(
                AXHelpers.attribute(kAXSelectedTextRangeAttribute, of: focused)
              ),
              NSMaxRange(selectedRange) <= (value as NSString).length else {
            return .notEditing
        }

        if let editable = AXHelpers.attribute("AXEditable", of: focused) as? Bool, !editable {
            return .notEditing
        }

        let selectedText = (value as NSString).substring(with: selectedRange)
        let windowValue = AXHelpers.attribute(kAXWindowAttribute, of: focused)
            ?? AXHelpers.attribute(kAXFocusedWindowAttribute, of: app)
        let windowRect: CGRect?
        if let windowValue, CFGetTypeID(windowValue) == AXUIElementGetTypeID() {
            windowRect = AXHelpers.rect(of: windowValue as! AXUIElement)
                ?? AXHelpers.containingWindowRect(of: focused)
        } else {
            windowRect = AXHelpers.containingWindowRect(of: focused)
        }
        return .editing(EditingContext(
            pid: pid,
            element: focused,
            value: value,
            selectedRange: selectedRange,
            selectedText: selectedText,
            elementRect: AXHelpers.rect(of: focused),
            windowRect: windowRect,
            selectionRect: AXHelpers.bounds(for: selectedRange, in: focused)
        ))
    }
}
