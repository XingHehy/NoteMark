import AppKit
import ApplicationServices

private struct SelectionStyleTarget: @unchecked Sendable {
    let editor: AXUIElement
    let range: NSRange
    let text: String

    func select(expectedValue: String? = nil) async -> String? {
        await Task.detached(priority: .userInitiated) {
            _ = AXUIElementSetMessagingTimeout(editor, 0.08)
            defer { _ = AXUIElementSetMessagingTimeout(editor, 0) }
            guard let value = AXHelpers.attribute(kAXValueAttribute, of: editor) as? String,
                  expectedValue == nil || expectedValue == value,
                  NSMaxRange(range) <= (value as NSString).length,
                  (value as NSString).substring(with: range) == text else { return nil }
            _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard AXHelpers.setSelectedRange(range, in: editor),
                  AXHelpers.range(AXHelpers.attribute(kAXSelectedTextRangeAttribute, of: editor)) == range else { return nil }
            return value
        }.value
    }
}

@MainActor
enum SelectionTextStyleAction {
    static func perform(_ style: SelectionTextStyleTransform.Style, editor: AXUIElement,
                        pid: pid_t, range: NSRange, selectedText: String) async -> NotesHighlightAction.Report {
        let target = SelectionStyleTarget(editor: editor, range: range, text: selectedText)
        guard isActive(pid), let originalValue = await target.select() else {
            return failure(style, "selection changed")
        }
        guard let snapshot = ClipboardSnapshot.capture() else {
            return failure(style, "could not preserve clipboard")
        }
        let board = NSPasteboard.general
        var ownedChangeCount: Int?
        defer {
            if let ownedChangeCount { snapshot.restore(ifUnchangedSince: ownedChangeCount) }
        }

        let beforeCopy = board.changeCount
        guard isActive(pid), sendKey(0x08, pid: pid) else { return failure(style, "copy unavailable") }
        guard await waitForCopy(board, after: beforeCopy) else { return failure(style, "copy timed out") }
        ownedChangeCount = board.changeCount
        guard let source = readRichText(board), source.string == selectedText else {
            return failure(style, "exact selected rich text unavailable; text kept")
        }

        let transformed = SelectionTextStyleTransform.toggled(style, in: source)
        let whole = NSRange(location: 0, length: source.length)
        var containsAttachment = false
        source.enumerateAttribute(.attachment, in: whole) { value, _, _ in
            if value != nil { containsAttachment = true }
        }
        let documentType: NSAttributedString.DocumentType = containsAttachment ? .rtfd : .rtf
        guard let data = try? transformed.text.data(from: whole, documentAttributes: [.documentType: documentType]),
              isActive(pid), await target.select(expectedValue: originalValue) != nil,
              board.changeCount == ownedChangeCount else {
            return failure(style, "selection or clipboard changed before paste")
        }
        let item = NSPasteboardItem()
        guard item.setData(data, forType: containsAttachment ? .rtfd : .rtf),
              item.setString(selectedText, forType: .string) else {
            return failure(style, "could not encode selected rich text")
        }
        board.clearContents()
        let written = board.writeObjects([item])
        ownedChangeCount = board.changeCount
        guard written, sendKey(0x09, pid: pid) else { return failure(style, "rich text paste unavailable") }

        try? await Task.sleep(for: .milliseconds(50))
        guard isActive(pid), await target.select(expectedValue: originalValue) != nil else {
            return failure(style, "editor changed after paste")
        }
        let beforeVerification = board.changeCount
        guard sendKey(0x08, pid: pid), await waitForCopy(board, after: beforeVerification) else {
            return failure(style, "could not read back applied style")
        }
        ownedChangeCount = board.changeCount
        guard let verified = readRichText(board), verified.string == selectedText,
              SelectionTextStyleTransform.isEnabled(style, in: verified) == transformed.enabled else {
            return failure(style, "native rich-text readback did not confirm the requested style")
        }
        return NotesHighlightAction.Report(applied: true,
            detail: "\(style.rawValue): \(transformed.enabled ? "enabled" : "cleared"); verified native rich text")
    }

    private static func failure(_ style: SelectionTextStyleTransform.Style, _ detail: String) -> NotesHighlightAction.Report {
        NotesHighlightAction.Report(applied: false, detail: "\(style.rawValue): \(detail)")
    }

    private static func isActive(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private static func sendKey(_ key: CGKeyCode, pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    private static func waitForCopy(_ board: NSPasteboard, after count: Int) async -> Bool {
        for _ in 0..<24 {
            try? await Task.sleep(for: .milliseconds(15))
            if board.changeCount != count { return true }
        }
        return false
    }

    private static func readRichText(_ board: NSPasteboard) -> NSAttributedString? {
        if let data = board.data(forType: .rtfd),
           let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil) {
            return text
        }
        if let data = board.data(forType: .rtf) { return NSAttributedString(rtf: data, documentAttributes: nil) }
        return nil
    }
}
