import AppKit
import CoreGraphics
import Foundation

@MainActor
struct SlashCommandExecutor {
    private let monitor = NotesContextMonitor()

    func remove(_ command: SlashCommand, from original: EditingContext) async -> String? {
        guard case .editing(let current) = monitor.snapshot(),
              current.pid == original.pid,
              CFEqual(current.element, original.element),
              current.value == original.value,
              current.selectedRange == original.selectedRange,
              current.currentLine == command.rawValue else { return nil }
        let length = command.rawValue.utf16.count
        let range = NSRange(location: original.selectedRange.location - length,
                            length: length)
        guard AXHelpers.setSelectedRange(range, in: original.element),
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source,
                                 virtualKey: 0x33, keyDown: true),
              let up = CGEvent(keyboardEventSource: source,
                               virtualKey: 0x33, keyDown: false) else { return nil }
        down.postToPid(original.pid)
        up.postToPid(original.pid)
        let expected = (original.value as NSString).replacingCharacters(in: range, with: "")
        for _ in 0..<25 {
            try? await Task.sleep(for: .milliseconds(15))
            if case .editing(let latest) = monitor.snapshot(),
               latest.pid == original.pid, latest.value == expected {
                return expected
            }
        }
        return nil
    }
}
