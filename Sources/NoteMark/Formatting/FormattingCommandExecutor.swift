import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
struct FormattingCommandExecutor {
    private let monitor: NotesContextMonitor

    init(monitor: NotesContextMonitor) {
        self.monitor = monitor
    }

    func perform(_ trigger: MarkdownTrigger, from original: EditingContext) async -> String {
        guard matches(original, trigger: trigger) else { return "Editor changed; \(trigger.command.label) skipped" }

        let matchedLength = original.currentLine.utf16.count
        let triggerRange = NSRange(
            location: original.selectedRange.location - matchedLength,
            length: matchedLength
        )
        let expected = (original.value as NSString).replacingCharacters(
            in: triggerRange,
            with: ""
        )

        if AXHelpers.setSelectedRange(triggerRange, in: original.element),
           AXHelpers.selectedRange(of: original.element) == triggerRange {
            guard sendKey(0x33, to: original.pid) else { return "Could not send Backspace" }
        } else {
            for _ in 0..<matchedLength {
                guard sendKey(0x33, to: original.pid) else { return "Could not send Backspace" }
            }
        }

        var deleted = false
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(15))
            guard case .editing(let current) = monitor.snapshot(), current.pid == original.pid else {
                return "Editor lost focus after removing trigger"
            }
            if current.value == expected,
               current.selectedRange == NSRange(location: triggerRange.location, length: 0) {
                deleted = true
                break
            }
        }
        guard deleted else { return "Could not confirm trigger removal" }
        let shortcut = trigger.command.shortcut
        guard sendKey(shortcut.keyCode, flags: shortcut.flags, to: original.pid) else {
            return "Could not send \(trigger.command.label) shortcut"
        }
        return "Sent \(trigger.command.label) shortcut"
    }

    private func matches(_ original: EditingContext, trigger: MarkdownTrigger) -> Bool {
        let matchedLength = original.currentLine.utf16.count
        guard matchedLength > 0,
              original.selectedRange.location >= matchedLength,
              case .editing(let current) = monitor.snapshot() else { return false }
        return current.pid == original.pid &&
            CFEqual(current.element, original.element) &&
            current.value == original.value &&
            current.selectedRange == original.selectedRange &&
            trigger.matches(line: current.currentLine)
    }

    private func sendKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], to pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        down.flags = flags
        up.flags = flags
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
