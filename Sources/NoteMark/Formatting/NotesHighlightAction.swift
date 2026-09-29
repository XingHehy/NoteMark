import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
enum NotesHighlightAction {
    static func apply(to editor: AXUIElement, pid: pid_t, range: NSRange,
                      selectedText: String) async -> Bool {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString,
                                          true as CFTypeRef)
        guard AXHelpers.setSelectedRange(range, in: editor),
              AXHelpers.range(AXHelpers.attribute(kAXSelectedTextRangeAttribute, of: editor)) == range,
              selectedTextMatches(selectedText, in: editor),
              let windowValue = AXHelpers.attribute(kAXFocusedWindowAttribute, of: app),
              CFGetTypeID(windowValue) == AXUIElementGetTypeID() else {
            return false
        }
        let window = windowValue as! AXUIElement
        guard let format = findControl(in: window, matching: isFormatControl) else {
            return false
        }
        if findHighlight(in: app) == nil,
           AXUIElementPerformAction(format, kAXPressAction as CFString) != .success {
            return false
        }

        for _ in 0..<20 {
            if let highlight = findHighlight(in: app),
               AXHelpers.range(AXHelpers.attribute(kAXSelectedTextRangeAttribute, of: editor)) == range,
               selectedTextMatches(selectedText, in: editor),
               AXUIElementPerformAction(highlight, kAXPressAction as CFString) == .success {
                await closeFormatPopover(format: format, app: app, pid: pid, editor: editor)
                return true
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        await closeFormatPopover(format: format, app: app, pid: pid, editor: editor)
        return false
    }

    private static func closeFormatPopover(format: AXUIElement, app: AXUIElement, pid: pid_t,
                                           editor: AXUIElement) async {
        if findHighlight(in: app) != nil {
            _ = AXUIElementPerformAction(format, kAXPressAction as CFString)
            try? await Task.sleep(for: .milliseconds(20))
        }
        if findHighlight(in: app) != nil,
           let source = CGEventSource(stateID: .hidSystemState),
           let down = CGEvent(keyboardEventSource: source, virtualKey: 0x35, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: 0x35, keyDown: false) {
            down.postToPid(pid)
            up.postToPid(pid)
            try? await Task.sleep(for: .milliseconds(20))
        }
        _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString,
                                          true as CFTypeRef)
    }

    private static func findHighlight(in app: AXUIElement) -> AXUIElement? {
        let roots = [AXHelpers.attribute(kAXFocusedUIElementAttribute, of: app),
                     AXHelpers.attribute(kAXFocusedWindowAttribute, of: app), app as CFTypeRef]
            .compactMap { value -> AXUIElement? in
                guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
                return (value as! AXUIElement)
            }
        return roots.lazy.compactMap { findControl(in: $0, matching: isHighlightControl) }.first
    }

    private static func findControl(in root: AXUIElement,
                                    matching predicate: (String) -> Bool) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var index = 0
        while index < queue.count && index < 400 {
            let (element, depth) = queue[index]
            index += 1
            if let role = AXHelpers.attribute(kAXRoleAttribute, of: element) as? String,
               [kAXButtonRole, kAXMenuButtonRole, kAXMenuItemRole, kAXCheckBoxRole].contains(role),
               labels(of: element).contains(where: predicate) {
                return element
            }
            guard depth < 10,
                  let children = AXHelpers.attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] else {
                continue
            }
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return nil
    }

    private static func labels(of element: AXUIElement) -> [String] {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
            .compactMap { AXHelpers.attribute($0, of: element) as? String }
    }

    private static func selectedTextMatches(_ expected: String, in editor: AXUIElement) -> Bool {
        guard let selected = AXHelpers.attribute(kAXSelectedTextAttribute, of: editor) as? String else {
            return true
        }
        return selected == expected
    }

    private static func isFormatControl(_ label: String) -> Bool {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "format" || value == "text format" || value == "字体" ||
            value == "格式" || value == "文本格式" || value == "formatting"
    }

    private static func isHighlightControl(_ label: String) -> Bool {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "highlight" || value == "highlight text" ||
            value == "highlight selected text" || value == "高亮标记" ||
            value == "高亮" || value == "高亮显示" || value == "高亮所选文本" ||
            value == "高亮标记所选文本"
    }
}
