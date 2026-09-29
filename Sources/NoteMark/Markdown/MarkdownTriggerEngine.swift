import Foundation

/// Requires two identical editor snapshots before acting, so an IME composition
/// or a quickly edited line cannot trigger a formatting command prematurely.
struct MarkdownTriggerEngine {
    private struct Candidate: Equatable {
        let pid: pid_t
        let value: String
        let caret: Int
        let trigger: MarkdownTrigger
    }

    private var candidate: Candidate?
    private var suppressed: Candidate?

    mutating func reset() {
        candidate = nil
        suppressed = nil
    }

    mutating func suppress(_ context: EditingContext, trigger: MarkdownTrigger) {
        candidate = nil
        suppressed = Candidate(
            pid: context.pid, value: context.value,
            caret: context.selectedRange.location, trigger: trigger
        )
    }

    mutating func observe(
        _ context: EditingContext,
        enabledCommands: Set<FormattingCommand>,
        enabledDividerMarkers: Set<String> = ["--- ", "*** ", "___ "]
    ) -> MarkdownTrigger? {
        guard context.selectedRange.length == 0,
              let trigger = MarkdownTrigger.all.first(where: {
                  $0.literal == context.currentLine &&
                  enabledCommands.contains($0.command) &&
                  ($0.command != .divider || enabledDividerMarkers.contains($0.literal))
              }) else {
            reset()
            return nil
        }

        let next = Candidate(
            pid: context.pid, value: context.value,
            caret: context.selectedRange.location, trigger: trigger
        )
        if suppressed == next { return nil }
        suppressed = nil
        if candidate == next {
            reset()
            return trigger
        }
        candidate = next
        return nil
    }
}
