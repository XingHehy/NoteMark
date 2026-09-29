import Foundation

/// Converts only after two identical snapshots, avoiding partial IME compositions.
struct InlineMarkdownEngine {
    private struct Candidate: Equatable {
        let pid: pid_t
        let value: String
        let caret: Int
        let trigger: InlineMarkdownTrigger
    }

    private var candidate: Candidate?
    private var suppressed: Candidate?

    mutating func reset() {
        candidate = nil
        suppressed = nil
    }

    mutating func suppress(_ context: EditingContext, trigger: InlineMarkdownTrigger) {
        candidate = nil
        suppressed = Candidate(pid: context.pid, value: context.value,
                               caret: context.selectedRange.location, trigger: trigger)
    }

    mutating func observe(
        _ context: EditingContext,
        enabledStyles: Set<InlineStyle>
    ) -> InlineMarkdownTrigger? {
        guard context.selectedRange.length == 0,
              let trigger = InlineMarkdownTrigger.match(
                in: context.value,
                caret: context.selectedRange.location,
                enabledStyles: enabledStyles
              ) else {
            reset()
            return nil
        }

        let next = Candidate(pid: context.pid, value: context.value,
                             caret: context.selectedRange.location, trigger: trigger)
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
