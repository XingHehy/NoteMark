import ApplicationServices
import AppKit
import Foundation

enum NotesContextStatus {
    case inactive
    case notEditing
    case accessibilityDenied
    case editing(EditingContext)
}

struct NotesContextMonitor {
    func snapshot() -> NotesContextStatus {
        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.bundleIdentifier == "com.apple.Notes",
              !frontmost.isTerminated else {
            return .inactive
        }
        guard frontmost.isFinishedLaunching else {
            return .notEditing
        }
        let pid = frontmost.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.15)

        let appFocus = AXHelpers.attributeResult(kAXFocusedUIElementAttribute, of: app)
        if appFocus.error == .apiDisabled,
           AXHelpers.attributeResult(kAXWindowsAttribute, of: app).error == .apiDisabled {
            return .accessibilityDenied
        }

        let focused: AXUIElement? = if let value = appFocus.value,
                                       CFGetTypeID(value) == AXUIElementGetTypeID() {
            (value as! AXUIElement)
        } else {
            nil
        }
        let systemFocused = focusedElement(of: AXUIElementCreateSystemWide())

        if let actual = systemFocused, belongsToNotes(actual, pid: pid) {
            if var context = editingContext(for: actual, pid: pid, app: app),
               context.isInTableCell {
                context.tableSelection = NotesTableSelection.read(in: actual)
                return .editing(context)
            }
            if let cell = tableCell(containing: actual),
               let editor = cellEditor(in: cell),
               var context = editingContext(for: editor, pid: pid, app: app) {
                context.tableSelection = NotesTableSelection.read(in: editor)
                return .editing(context)
            }
        }
        if let focused {
            if var context = editingContext(for: focused, pid: pid, app: app),
               context.isInTableCell {
                context.tableSelection = NotesTableSelection.read(in: focused)
                return .editing(context)
            }
            if let cell = tableCell(containing: focused),
               let editor = cellEditor(in: cell),
               var context = editingContext(for: editor, pid: pid, app: app) {
                context.tableSelection = NotesTableSelection.read(in: editor)
                return .editing(context)
            }
        }

        // Notes instantiates a text editor underneath the active cell. During
        // a note switch it can exist before either focus attribute catches up.
        if let point = CGEvent(source: nil)?.location {
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
               let hit, let cell = tableCell(containing: hit),
               let editor = cellEditor(in: cell),
               var context = editingContext(for: editor, pid: pid, app: app) {
                context.tableSelection = NotesTableSelection.read(in: editor)
                return .editing(context)
            }
        }

        let isSearchField = focused.map {
            role(of: $0) == kAXTextFieldRole &&
                (AXHelpers.attribute(kAXSubroleAttribute, of: $0) as? String) == kAXSearchFieldSubrole
        } ?? false

        if focused == nil && systemFocused == nil {
            if let context = activeTableContext(in: app, pid: pid, allowUnfocusedCellEditor: true) {
                return .editing(context)
            }
            return .notEditing
        }

        guard let fallback = focused ?? systemFocused, belongsToNotes(fallback, pid: pid) else {
            return .notEditing
        }
        var current = fallback
        for _ in 0..<12 {
            if var context = editingContext(for: current, pid: pid, app: app) {
                if context.selectedRange.length == 0 || context.isInTableCell {
                    context.tableSelection = NotesTableSelection.read(in: fallback)
                }
                if !context.isInTableCell, context.tableSelection == nil,
                   context.selectedRange.length == 0, !isSearchField,
                   let tableContext = activeTableContext(in: app, pid: pid, allowUnfocusedCellEditor: false) {
                    return .editing(tableContext)
                }
                return .editing(context)
            }
            guard let parent = parent(of: current) else { break }
            current = parent
        }
        if !isSearchField,
           let tableContext = activeTableContext(in: app, pid: pid, allowUnfocusedCellEditor: false) {
            return .editing(tableContext)
        }
        return .notEditing
    }

    private func cellEditor(in cell: AXUIElement) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(cell, 0)]
        var seen: [AXUIElement] = []
        var index = 0
        while index < queue.count, seen.count < 32 {
            let (node, depth) = queue[index]
            index += 1
            guard !seen.contains(where: { CFEqual($0, node) }) else { continue }
            seen.append(node)
            if depth > 0 {
                let nodeRole = role(of: node)
                if nodeRole == kAXTextAreaRole || nodeRole == kAXTextFieldRole {
                    return node
                }
            }
            guard depth < 4 else { continue }
            let children = AXHelpers.attribute(kAXChildrenAttribute, of: node) as? [AXUIElement] ?? []
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return nil
    }

    private func activeTableContext(in app: AXUIElement, pid: pid_t,
                                    allowUnfocusedCellEditor: Bool) -> EditingContext? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.025
        let windowElement: AXUIElement? = {
            if let focusedWindow = elementAttribute(kAXFocusedWindowAttribute, of: app)
                ?? elementAttribute(kAXMainWindowAttribute, of: app) {
                return focusedWindow
            }
            return (AXHelpers.attribute(kAXWindowsAttribute, of: app) as? [AXUIElement])?.first
        }()
        guard let windowElement else { return nil }

        let noteTextArea = findNoteBodyTextArea(in: windowElement, until: deadline)
        guard let noteTextArea else { return nil }

        let tables = findEmbeddedTables(in: noteTextArea, until: deadline)
        var selectedCandidate: EditingContext?
        var fallbackCandidate: EditingContext?

        for table in tables {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            if let selection = NotesTableSelection.read(table: table),
               var doc = editingContext(for: noteTextArea, pid: pid, app: app) {
                doc.tableSelection = selection
                return doc
            }

            let cells = cells(in: table, until: deadline)
            for cell in cells {
                guard ProcessInfo.processInfo.systemUptime < deadline else { break }
                guard let editor = cellEditor(in: cell),
                      var context = editingContext(for: editor, pid: pid, app: app) else { continue }
                context.tableSelection = NotesTableSelection.read(in: editor)
                if AXHelpers.attribute(kAXFocusedAttribute, of: editor) as? Bool == true {
                    return context
                }
                if context.selectedRange.length > 0, selectedCandidate == nil {
                    selectedCandidate = context
                } else if allowUnfocusedCellEditor, fallbackCandidate == nil {
                    fallbackCandidate = context
                }
            }
        }
        return selectedCandidate ?? fallbackCandidate
    }

    private func elementAttribute(_ name: String, of element: AXUIElement) -> AXUIElement? {
        guard let value = AXHelpers.attribute(name, of: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func findNoteBodyTextArea(in window: AXUIElement, until deadline: TimeInterval) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var seen: [AXUIElement] = []
        var index = 0
        while index < queue.count, seen.count < 180, ProcessInfo.processInfo.systemUptime < deadline {
            let (node, depth) = queue[index]
            index += 1
            guard !seen.contains(where: { CFEqual($0, node) }) else { continue }
            seen.append(node)
            let nodeRole = role(of: node)
            if nodeRole == kAXMenuBarRole || nodeRole == kAXToolbarRole || nodeRole == kAXOutlineRole {
                continue
            }
            if nodeRole == kAXTextAreaRole,
               tableCell(containing: node) == nil,
               (AXHelpers.attribute("AXEditable", of: node) as? Bool) != false {
                return node
            }
            guard depth < 12 else { continue }
            let children = AXHelpers.attribute(kAXChildrenAttribute, of: node) as? [AXUIElement] ?? []
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return nil
    }

    private func findEmbeddedTables(in textArea: AXUIElement, until deadline: TimeInterval) -> [AXUIElement] {
        var queue: [(AXUIElement, Int)] = [(textArea, 0)]
        var seen: [AXUIElement] = []
        var tables: [AXUIElement] = []
        var index = 0
        while index < queue.count, seen.count < 80, ProcessInfo.processInfo.systemUptime < deadline {
            let (node, depth) = queue[index]
            index += 1
            guard !seen.contains(where: { CFEqual($0, node) }) else { continue }
            seen.append(node)
            if depth > 0, role(of: node) == kAXTableRole {
                tables.append(node)
                continue
            }
            guard depth < 4 else { continue }
            let children = AXHelpers.attribute(kAXChildrenAttribute, of: node) as? [AXUIElement] ?? []
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return tables
    }

    private func cells(in table: AXUIElement, until deadline: TimeInterval) -> [AXUIElement] {
        var queue: [(AXUIElement, Int)] = [(table, 0)]
        var seen: [AXUIElement] = []
        var result: [AXUIElement] = []
        var index = 0
        while index < queue.count, seen.count < 120, ProcessInfo.processInfo.systemUptime < deadline {
            let (node, depth) = queue[index]
            index += 1
            guard !seen.contains(where: { CFEqual($0, node) }) else { continue }
            seen.append(node)
            if depth > 0, role(of: node) == kAXCellRole {
                result.append(node)
                continue
            }
            guard depth < 4 else { continue }
            let children = (AXHelpers.attribute(kAXChildrenAttribute, of: node) as? [AXUIElement] ?? []) +
                (depth == 0 ? (AXHelpers.attribute(kAXRowsAttribute, of: node) as? [AXUIElement] ?? []) : [])
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return result
    }

    private func focusedElement(of element: AXUIElement) -> AXUIElement? {
        guard let value = AXHelpers.attribute(kAXFocusedUIElementAttribute, of: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func belongsToNotes(_ element: AXUIElement, pid: pid_t) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(element, &owner) == .success && owner == pid
    }

    func documentContext(for context: EditingContext) -> EditingContext? {
        guard tableCell(containing: context.element) != nil else { return context }
        let app = AXUIElementCreateApplication(context.pid)
        var current = context.element
        for _ in 0..<12 {
            guard let parent = parent(of: current) else { break }
            if role(of: parent) == kAXTextAreaRole,
               tableCell(containing: parent) == nil,
               let document = editingContext(for: parent, pid: context.pid, app: app) {
                return document
            }
            current = parent
        }
        return nil
    }

    private func parent(of element: AXUIElement) -> AXUIElement? {
        guard let value = AXHelpers.attribute(kAXParentAttribute, of: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func role(of element: AXUIElement) -> String? {
        AXHelpers.attribute(kAXRoleAttribute, of: element) as? String
    }

    private func tableCell(containing element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<12 {
            if role(of: current) == kAXCellRole { return current }
            guard let parent = parent(of: current) else { break }
            current = parent
        }
        return nil
    }

    private func editingContext(for focused: AXUIElement, pid: pid_t,
                                app: AXUIElement) -> EditingContext? {
        let cell = tableCell(containing: focused)
        let role = role(of: focused)
        guard role == kAXTextAreaRole || role == kAXTextFieldRole,
              let value = AXHelpers.attribute(kAXValueAttribute, of: focused) as? String else {
            return nil
        }

        let text = value as NSString
        let selectedRange: NSRange
        if let range = AXHelpers.selectedRange(of: focused),
           range.location <= text.length, range.length <= text.length - range.location {
            selectedRange = range
        } else if cell != nil {
            // A cell can receive focus before Notes exposes a caret or selection.
            // Keep the corner toolbar available during this state.
            if let selection = AXHelpers.attribute(kAXSelectedTextAttribute, of: focused) as? String,
               !selection.isEmpty {
                let first = text.range(of: selection, options: .literal)
                let last = text.range(of: selection, options: [.literal, .backwards])
                selectedRange = first.location != NSNotFound && first == last
                    ? first : NSRange(location: 0, length: 0)
            } else {
                selectedRange = NSRange(location: 0, length: 0)
            }
        } else {
            return nil
        }

        if let editable = AXHelpers.attribute("AXEditable", of: focused) as? Bool, !editable {
            return nil
        }

        let selectedText = text.substring(with: selectedRange)
        let windowValue = AXHelpers.attribute(kAXWindowAttribute, of: focused)
            ?? AXHelpers.attribute(kAXFocusedWindowAttribute, of: app)
        let windowRect: CGRect?
        if let windowValue, CFGetTypeID(windowValue) == AXUIElementGetTypeID() {
            windowRect = AXHelpers.rect(of: windowValue as! AXUIElement)
                ?? AXHelpers.containingWindowRect(of: focused)
        } else {
            windowRect = AXHelpers.containingWindowRect(of: focused)
        }
        let bounds = AXHelpers.selectionBounds(for: selectedRange, in: focused)
        let selectionRect: CGRect?
        if selectedRange.length > 0, let cell, let cellRect = AXHelpers.rect(of: cell),
           bounds.map({ !$0.isEmpty && $0.intersects(cellRect) }) != true {
            selectionRect = cellRect
        } else {
            selectionRect = bounds
        }
        return EditingContext(
            pid: pid,
            element: focused,
            value: value,
            selectedRange: selectedRange,
            selectedText: selectedText,
            elementRect: AXHelpers.rect(of: focused),
            windowRect: windowRect,
            selectionRect: selectionRect,
            isInTableCell: cell != nil
        )
    }
}
