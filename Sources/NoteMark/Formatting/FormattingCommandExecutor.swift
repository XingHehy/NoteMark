import AppKit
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

        // Every MVP trigger is ASCII; one Backspace removes one UTF-16 unit.
        let triggerLength = trigger.literal.utf16.count
        for _ in 0..<triggerLength {
            guard sendKey(0x33, to: original.pid) else { return "Could not send Backspace" }
        }

        let expected = (original.value as NSString).replacingCharacters(
            in: NSRange(location: original.selectedRange.location - triggerLength, length: triggerLength),
            with: ""
        )
        var deleted = false
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(15))
            guard case .editing(let current) = monitor.snapshot(), current.pid == original.pid else {
                return "Editor lost focus after removing trigger"
            }
            if current.value == expected,
               current.selectedRange == NSRange(location: original.selectedRange.location - triggerLength, length: 0) {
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
        guard original.selectedRange.location >= trigger.literal.utf16.count,
              case .editing(let current) = monitor.snapshot() else { return false }
        return current.pid == original.pid &&
            CFEqual(current.element, original.element) &&
            current.value == original.value &&
            current.selectedRange == original.selectedRange &&
            current.currentLine == trigger.literal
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
