import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
struct InlineFormattingExecutor {
    private let monitor: NotesContextMonitor

    init(monitor: NotesContextMonitor) {
        self.monitor = monitor
    }

    func perform(_ trigger: InlineMarkdownTrigger, from original: EditingContext) async -> String {
        guard matches(original, trigger: trigger) else { return "Editor changed; inline format skipped" }
        if trigger.style == .highlight {
            return await performHighlight(trigger, from: original)
        }
        guard let savedClipboard = ClipboardSnapshot.capture() else {
            return "Could not preserve clipboard; inline format skipped"
        }
        guard let rtf = richText(for: trigger, in: original) else {
            return "Could not create rich text; inline format skipped"
        }
        guard AXHelpers.setSelectedRange(trigger.fullRange, in: original.element) else {
            return "Could not select inline Markdown"
        }
        guard case .editing(let selected) = monitor.snapshot(),
              selected.pid == original.pid,
              CFEqual(selected.element, original.element),
              selected.value == original.value,
              selected.selectedRange == trigger.fullRange else {
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
            return "Could not confirm inline selection"
        }

        let pasteboard = NSPasteboard.general
        let item = NSPasteboardItem()
        guard item.setData(rtf, forType: .rtf),
              item.setString(trigger.content, forType: .string) else {
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
            return "Could not prepare rich text paste"
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            savedClipboard.restore(ifUnchangedSince: pasteboard.changeCount)
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
            return "Could not prepare rich text paste"
        }
        let pasteChangeCount = pasteboard.changeCount
        defer { savedClipboard.restore(ifUnchangedSince: pasteChangeCount) }

        guard sendPaste(to: original.pid) else {
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
            return "Could not paste inline format"
        }

        let expected = (original.value as NSString).replacingCharacters(
            in: trigger.fullRange, with: trigger.content
        )
        for _ in 0..<48 {
            try? await Task.sleep(for: .milliseconds(15))
            guard case .editing(let current) = monitor.snapshot(), current.pid == original.pid else {
                return "Editor lost focus during inline formatting"
            }
            if current.value == expected {
                let caret = trigger.fullRange.location + (trigger.content as NSString).length
                _ = AXHelpers.setSelectedRange(NSRange(location: caret, length: 0),
                                               in: original.element)
                return "Applied \(trigger.style.rawValue) inline format"
            }
        }
        if case .editing(let current) = monitor.snapshot(), current.value == original.value {
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
        }
        return "Could not confirm inline formatting"
    }

    private func performHighlight(_ trigger: InlineMarkdownTrigger,
                                  from original: EditingContext) async -> String {
        guard await NotesHighlightAction.apply(to: original.element, pid: original.pid,
                                               range: trigger.contentRange,
                                               selectedText: trigger.content) else {
            _ = AXHelpers.setSelectedRange(original.selectedRange, in: original.element)
            return "Could not apply Notes highlight; Markdown kept"
        }
        guard AXHelpers.attribute(kAXValueAttribute, of: original.element) as? String == original.value else {
            return "Editor changed after Notes highlight; Markdown kept"
        }

        let closing = NSRange(location: NSMaxRange(trigger.contentRange),
                              length: (trigger.style.marker as NSString).length)
        let afterClosing = (original.value as NSString).replacingCharacters(in: closing, with: "")
        guard await deleteMarker(closing, from: original, expected: afterClosing) else {
            return "Could not remove closing highlight marker"
        }

        let opening = NSRange(location: trigger.fullRange.location, length: closing.length)
        let afterOpening = (afterClosing as NSString).replacingCharacters(in: opening, with: "")
        guard await deleteMarker(opening, from: original, expected: afterOpening) else {
            return "Could not remove opening highlight marker"
        }
        let caret = trigger.fullRange.location + (trigger.content as NSString).length
        _ = AXHelpers.setSelectedRange(NSRange(location: caret, length: 0), in: original.element)
        return "Applied native Notes highlight"
    }

    private func deleteMarker(_ range: NSRange, from context: EditingContext,
                              expected: String) async -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == context.pid,
              AXHelpers.setSelectedRange(range, in: context.element),
              AXHelpers.range(AXHelpers.attribute(kAXSelectedTextRangeAttribute,
                                                 of: context.element)) == range else {
            return false
        }
        let selectedText = AXHelpers.attribute(kAXSelectedTextAttribute,
                                               of: context.element) as? String
        guard (selectedText == nil || selectedText == "=="),
              sendDelete(to: context.pid) else { return false }
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(15))
            if AXHelpers.attribute(kAXValueAttribute, of: context.element) as? String == expected {
                return true
            }
        }
        return false
    }

    private func matches(_ original: EditingContext, trigger: InlineMarkdownTrigger) -> Bool {
        guard case .editing(let current) = monitor.snapshot() else { return false }
        return current.pid == original.pid &&
            CFEqual(current.element, original.element) &&
            current.value == original.value &&
            current.selectedRange == original.selectedRange &&
            InlineMarkdownTrigger.match(
                in: current.value,
                caret: current.selectedRange.location,
                enabledStyles: [trigger.style]
            ) == trigger
    }

    private func richText(for trigger: InlineMarkdownTrigger,
                          in context: EditingContext) -> Data? {
        let source = AXHelpers.attributedString(for: trigger.contentRange, in: context.element)
        let text: NSMutableAttributedString
        if let source, source.string == trigger.content {
            text = NSMutableAttributedString(attributedString: source)
        } else {
            text = NSMutableAttributedString(string: trigger.content)
        }
        let whole = NSRange(location: 0, length: text.length)
        guard whole.length > 0 else { return nil }

        switch trigger.style {
        case .bold, .italic:
            var fontRuns: [(NSRange, NSFont)] = []
            text.enumerateAttribute(.font, in: whole) { value, range, _ in
                fontRuns.append((range, value as? NSFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)))
            }
            for (range, font) in fontRuns {
                let replacement: NSFont
                switch trigger.style {
                case .bold:
                    replacement = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                case .italic:
                    replacement = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                case .strikethrough:
                    replacement = font
                case .highlight:
                    replacement = font
                }
                text.addAttribute(.font, value: replacement, range: range)
            }
        case .strikethrough:
            text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                              range: whole)
        case .highlight:
            break
        }

        return try? text.data(from: whole, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    private func sendPaste(to pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else {
            return false
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    private func sendDelete(to pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0x33, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0x33, keyDown: false) else {
            return false
        }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

}

@MainActor
private struct ClipboardSnapshot {
    let items: [NSPasteboardItem]

    static func capture() -> Self? {
        let pasteboard = NSPasteboard.general
        guard let originals = pasteboard.pasteboardItems else {
            return pasteboard.types?.isEmpty == false ? nil : Self(items: [])
        }
        let copies = originals.map { original -> NSPasteboardItem? in
            let copy = NSPasteboardItem()
            for type in original.types {
                guard let data = original.data(forType: type), copy.setData(data, forType: type) else {
                    return nil
                }
            }
            return copy
        }
        guard copies.allSatisfy({ $0 != nil }) else { return nil }
        return Self(items: copies.compactMap { $0 })
    }

    func restore(ifUnchangedSince changeCount: Int) {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount == changeCount else { return }
        pasteboard.clearContents()
        if !items.isEmpty { _ = pasteboard.writeObjects(items) }
    }
}
