import Foundation

enum SlashCommand: String, CaseIterable {
    case ask = "/ask"
    case search = "/search"
    case outline = "/outline"
    case ai = "/ai"
}

struct SlashCommandEngine {
    private struct Candidate: Equatable {
        let pid: pid_t
        let value: String
        let caret: Int
        let command: SlashCommand
    }

    private var candidate: Candidate?
    private var firstSeen = Date.distantPast
    private var suppressed: Candidate?

    mutating func reset() {
        candidate = nil
        suppressed = nil
    }

    mutating func observe(_ context: EditingContext) -> SlashCommand? {
        guard context.selectedRange.length == 0,
              let command = SlashCommand(rawValue: context.currentLine),
              context.selectedRange.location >= command.rawValue.utf16.count else {
            candidate = nil
            suppressed = nil
            return nil
        }
        let next = Candidate(pid: context.pid, value: context.value,
                             caret: context.selectedRange.location, command: command)
        if suppressed == next { return nil }
        if candidate != next {
            candidate = next
            firstSeen = Date()
            return nil
        }
        guard Date().timeIntervalSince(firstSeen) >= 0.20 else { return nil }
        suppressed = next
        candidate = nil
        return command
    }
}
