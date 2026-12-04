import AppKit
import ApplicationServices
import Foundation

enum NotesHighlightAction {
    enum Style: String, Sendable {
        case bold, italic, underline, strikethrough, highlight

        var labels: Set<String> {
            switch self {
            case .bold: ["bold", "粗体", "粗體"]
            case .italic: ["italic", "斜体", "斜體"]
            case .underline: ["underline", "下划线", "底線", "下劃線"]
            case .strikethrough: ["strikethrough", "strike through", "删除线", "刪除線", "中划线"]
            case .highlight: ["highlight", "highlight text", "高亮标记", "高亮", "高亮显示", "反白"]
            }
        }
    }

    struct Report: Sendable {
        let applied: Bool
        let detail: String
    }

    private struct ActionFailure: Error {
        let detail: String
    }

    // AX handles are immutable references to another process. Keep their
    // synchronous IPC on a worker, with one bounded operation at a time.
    private struct Request: @unchecked Sendable {
        let style: Style
        let editor: AXUIElement
        let pid: pid_t
        let range: NSRange
        let selectedText: String
        let preserveTableFocus: Bool
    }

    @MainActor
    static func apply(to editor: AXUIElement, pid: pid_t, range: NSRange,
                      selectedText: String) async -> Bool {
        let report = await perform(.highlight, to: editor, pid: pid,
                                   range: range, selectedText: selectedText)
        return report.applied
    }

    @MainActor
    static func perform(_ style: Style, to editor: AXUIElement, pid: pid_t,
                        range: NSRange, selectedText: String,
                        preserveTableFocus: Bool = false) async -> Report {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            return Report(applied: false, detail: "\(style.rawValue): Notes is no longer active")
        }
        let request = Request(style: style, editor: editor, pid: pid,
                              range: range, selectedText: selectedText,
                              preserveTableFocus: preserveTableFocus)
        return await Task.detached(priority: .userInitiated) {
            await execute(request)
        }.value
    }

    nonisolated static func applyToTableSelection(_ style: Style, pid: pid_t) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.75
        let app = AXUIElementCreateApplication(pid)
        guard let bar = read(kAXMenuBarAttribute, of: app, until: deadline),
              CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let format = find(in: bar as! AXUIElement, roles: [kAXMenuBarItemRole],
                                labels: ["format", "格式"], until: deadline),
              let command = find(in: format, roles: [kAXMenuItemRole],
                                 labels: style.labels, until: deadline),
              read(kAXEnabledAttribute, of: command, until: deadline) as? Bool == true else {
            return false
        }
        return (try? press(command, stage: "table style command")) != nil
    }

    private static func execute(_ request: Request) async -> Report {
        let (style, editor, pid, range, selectedText) =
            (request.style, request.editor, request.pid, request.range, request.selectedText)
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        let app = AXUIElementCreateApplication(pid)
        guard let originalValue = read(kAXValueAttribute, of: editor, until: deadline) as? String,
              let menuBarValue = read(kAXMenuBarAttribute, of: app, until: deadline),
              CFGetTypeID(menuBarValue) == AXUIElementGetTypeID() else {
            return Report(applied: false, detail: "\(style.rawValue): editor or menu bar unavailable")
        }
        let menuBar = menuBarValue as! AXUIElement
        guard let format = find(in: menuBar, roles: [kAXMenuBarItemRole],
                                labels: ["format", "格式"], until: deadline) else {
            return Report(applied: false, detail: "\(style.rawValue): Format menu not found")
        }

        let body = originalValue as NSString
        guard NSMaxRange(range) <= body.length, body.substring(with: range) == selectedText else {
            return Report(applied: false, detail: "\(style.rawValue): selection changed")
        }
        let preserveTableFocus = request.preserveTableFocus
        // For Notes tables, setting AXFocused on the cell editor can move
        // the insertion point to the first row of its column.
        func tableSelectionIsCurrent() -> Bool {
            guard let focused = read(kAXFocusedUIElementAttribute, of: app, until: deadline) else {
                return false
            }
            return CFEqual(focused, editor) && AXHelpers.selectedRange(of: editor) == range
        }
        defer {
            if !preserveTableFocus { closeMenus(format) }
            if !preserveTableFocus,
               AXHelpers.attribute(kAXValueAttribute, of: editor) as? String == originalValue {
                _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                _ = AXHelpers.setSelectedRange(range, in: editor)
            }
            _ = AXUIElementSetMessagingTimeout(editor, 0)
        }
        _ = AXUIElementSetMessagingTimeout(editor, 0.1)
        if !preserveTableFocus && (style != .italic || AXHelpers.selectedRange(of: editor) != range) {
            _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard AXHelpers.setSelectedRange(range, in: editor) else {
                return Report(applied: false, detail: "\(style.rawValue): selection restore failed")
            }
        }
        try? await Task.sleep(for: .milliseconds(25))
        let notesActive = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        guard notesActive,
              read(kAXValueAttribute, of: editor, until: deadline) as? String == originalValue,
              AXHelpers.selectedRange(of: editor) == range,
              (originalValue as NSString).substring(with: range) == selectedText else {
            return Report(applied: false, detail: "\(style.rawValue): editor or selection changed")
        }

        let beforeStyle = styleFingerprint(style, range: range, editor: editor)
        var report: Report
        do {
            let item: AXUIElement
            if preserveTableFocus {
                guard let command = find(in: format, roles: [kAXMenuItemRole],
                                         labels: style.labels, until: deadline) else {
                    throw ActionFailure(detail: "native style command unavailable for the current cell")
                }
                item = command
            } else {
                item = try await resolveStyle(style, format: format, until: deadline)
            }
            guard read(kAXEnabledAttribute, of: item, until: deadline) as? Bool != false else {
                throw ActionFailure(detail: "native style menu item disabled")
            }
            let beforeMark = menuMark(item)
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  read(kAXValueAttribute, of: editor, until: deadline) as? String == originalValue,
                  !preserveTableFocus || tableSelectionIsCurrent() else {
                throw ActionFailure(detail: "editor changed before menu command")
            }
            try press(item, stage: "style command")

            var textChanged = false
            for _ in 0..<6 {
                guard ProcessInfo.processInfo.systemUptime < deadline else { break }
                try? await Task.sleep(for: .milliseconds(20))
                if let beforeStyle, let after = styleFingerprint(style, range: range, editor: editor),
                   beforeStyle != after {
                    textChanged = true
                    break
                }
            }

            if textChanged {
                report = Report(applied: true, detail: "\(style.rawValue): verified text style changed")
            } else {
                // Do not reopen tracking menus to verify a completed command.
                let afterMark = menuMark(item)
                let markChanged = beforeMark != nil && afterMark != nil && beforeMark != afterMark
                report = Report(applied: markChanged, detail: markChanged
                    ? "\(style.rawValue): verified native menu state changed"
                    : "\(style.rawValue): menu command sent; no style change observed")
            }
        } catch let error as ActionFailure {
            report = Report(applied: false, detail: "\(style.rawValue): \(error.detail)")
        } catch {
            report = Report(applied: false, detail: "\(style.rawValue): native menu failed")
        }

        if !report.applied, ProcessInfo.processInfo.systemUptime >= deadline {
            return Report(applied: false, detail: "\(style.rawValue): operation timed out; menu cleanup requested")
        }
        return report
    }

    private static func resolveStyle(_ style: Style, format: AXUIElement,
                                     until deadline: TimeInterval) async throws -> AXUIElement {
        // AppKit exposes logical menu items even while their menus are closed.
        // Prefer that direct action over entering modal menu tracking.
        if let item = find(in: format, roles: [kAXMenuItemRole], labels: style.labels, until: deadline) {
            return item
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else {
            throw ActionFailure(detail: "menu lookup timed out")
        }
        try press(format, stage: "open Format menu")
        guard let font = await waitForItem(in: format, labels: ["font", "字体", "字體"], until: deadline) else {
            throw ActionFailure(detail: "Font submenu not found")
        }
        try press(font, stage: "open Font submenu")
        guard let item = await waitForItem(in: font, labels: style.labels, until: deadline) else {
            throw ActionFailure(detail: "style menu item not found")
        }
        guard AXHelpers.attribute(kAXEnabledAttribute, of: item) as? Bool != false else {
            throw ActionFailure(detail: "native style menu item disabled")
        }
        return item
    }

    private static func waitForItem(in root: AXUIElement, labels: Set<String>, until deadline: TimeInterval) async -> AXUIElement? {
        for _ in 0..<3 {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            if let item = find(in: root, roles: [kAXMenuItemRole], labels: labels, until: deadline) { return item }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return nil
    }

    private static func press(_ element: AXUIElement, stage: String) throws {
        _ = AXUIElementSetMessagingTimeout(element, 0.1)
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        // Modal menu tracking may start successfully without replying until it
        // ends. Inspect the next state; don't repeat a possibly applied toggle.
        guard result == .success || result == .cannotComplete else {
            throw ActionFailure(detail: "\(stage) failed (AX \(result.rawValue))")
        }
    }

    private static func cancel(_ element: AXUIElement) {
        _ = AXUIElementSetMessagingTimeout(element, 0.04)
        _ = AXUIElementPerformAction(element, kAXCancelAction as CFString)
    }

    private static func closeMenus(_ format: AXUIElement) {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.25
        if let font = find(in: format, roles: [kAXMenuItemRole], labels: ["font", "字体", "字體"], until: deadline) {
            for child in children(of: font, until: deadline) { cancel(child) }
            cancel(font)
        }
        for child in children(of: format, until: deadline) { cancel(child) }
        cancel(format)
    }

    private static func menuMark(_ element: AXUIElement) -> String? {
        _ = AXUIElementSetMessagingTimeout(element, 0.06)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXMenuItemMarkCharAttribute as CFString, &value)
        if result == .noValue { return "" }
        guard result == .success else { return nil }
        return value as? String ?? ""
    }

    private static func find(in root: AXUIElement, roles: Set<String>, labels: Set<String>, until deadline: TimeInterval) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var seen: [AXUIElement] = []
        var index = 0
        while index < queue.count && index < 100 && ProcessInfo.processInfo.systemUptime < deadline {
            let (element, depth) = queue[index]
            index += 1
            guard !seen.contains(where: { CFEqual($0, element) }) else { continue }
            seen.append(element)
            if let role = read(kAXRoleAttribute, of: element, until: deadline) as? String,
               roles.contains(role),
               [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { name in
                   guard let label = read(name, of: element, until: deadline) as? String else { return false }
                   return labels.contains(label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
               }) { return element }
            guard depth < 8 else { continue }
            queue.append(contentsOf: children(of: element, until: deadline).map { ($0, depth + 1) })
        }
        return nil
    }

    private static func read(_ name: String, of element: AXUIElement, until deadline: TimeInterval) -> CFTypeRef? {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
        _ = AXUIElementSetMessagingTimeout(element, 0.08)
        return AXHelpers.attribute(name, of: element)
    }

    private static func children(of element: AXUIElement, until deadline: TimeInterval) -> [AXUIElement] {
        read(kAXChildrenAttribute, of: element, until: deadline) as? [AXUIElement] ?? []
    }

    private static func styleFingerprint(_ style: Style, range: NSRange, editor: AXUIElement) -> String? {
        guard let text = AXHelpers.richText(for: range, in: editor), text.length == range.length else { return nil }
        var runs: [String] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, run, _ in
            if style == .bold || style == .italic {
                let font = attributes[.font] as? NSFont
                let axFont = attributes[NSAttributedString.Key("AXFont")] as? [String: Any]
                let name = font?.fontName ?? axFont?["AXFontName"] as? String ?? ""
                let slant = (attributes[.obliqueness] as? NSNumber)?.stringValue ?? ""
                runs.append("\(run.location):\(run.length):\(name):\(slant)")
                return
            }
            for (key, value) in attributes {
                let name = key.rawValue.lowercased()
                let relevant: Bool
                switch style {
                case .underline: relevant = name.contains("underline")
                case .bold, .italic: relevant = false
                case .strikethrough: relevant = name.contains("strike")
                case .highlight: relevant = name.contains("highlight") || name.contains("background") || name.contains("foreground")
                }
                guard relevant else { continue }
                let encoded: String
                if let number = value as? NSNumber {
                    encoded = number.stringValue
                } else if let color = colorDescription(value) {
                    encoded = color
                } else if let string = value as? String {
                    encoded = string
                } else { continue }
                runs.append("\(run.location):\(run.length):\(name):\(encoded)")
            }
        }
        return runs.sorted().joined(separator: "|")
    }

    private static func colorDescription(_ value: Any) -> String? {
        let color: NSColor?
        if let native = value as? NSColor {
            color = native
        } else if CFGetTypeID(value as CFTypeRef) == CGColor.typeID {
            color = NSColor(cgColor: value as! CGColor)
        } else {
            return nil
        }
        guard let rgb = color?.usingColorSpace(.sRGB) else { return nil }
        return "\(rgb.redComponent),\(rgb.greenComponent),\(rgb.blueComponent),\(rgb.alphaComponent)"
    }
}
