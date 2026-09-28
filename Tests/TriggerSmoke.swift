import ApplicationServices
import Foundation

@main
enum TriggerSmoke {
    static func main() {
        let enabled = Set(FormattingCommand.allCases)
        let prefix = "你好😀\n"

        for trigger in MarkdownTrigger.all {
            let value = prefix + trigger.literal
            let context = makeContext(value, caret: (value as NSString).length)
            precondition(context.currentLine == trigger.literal)

            var engine = MarkdownTriggerEngine()
            precondition(engine.observe(context, enabledCommands: enabled) == nil)
            precondition(engine.observe(context, enabledCommands: enabled) == trigger)
            engine.suppress(context, trigger: trigger)
            precondition(engine.observe(context, enabledCommands: enabled) == nil)
            precondition(engine.observe(context, enabledCommands: enabled) == nil)
        }

        var engine = MarkdownTriggerEngine()
        let inline = makeContext("Hello [] ", caret: 9)
        precondition(engine.observe(inline, enabledCommands: enabled) == nil)
        precondition(engine.observe(inline, enabledCommands: enabled) == nil)

        let selected = makeContext("[] ", caret: 2, length: 1)
        precondition(engine.observe(selected, enabledCommands: enabled) == nil)

        let disabled = enabled.subtracting([.checklist])
        let checklist = makeContext("[] ", caret: 3)
        precondition(engine.observe(checklist, enabledCommands: disabled) == nil)
        precondition(engine.observe(checklist, enabledCommands: disabled) == nil)

        print("Passed: nine triggers, UTF-16, line start, selection, disabled command")
    }

    private static func makeContext(_ value: String, caret: Int, length: Int = 0) -> EditingContext {
        EditingContext(
            pid: 1,
            element: AXUIElementCreateSystemWide(),
            value: value,
            selectedRange: NSRange(location: caret, length: length),
            selectedText: "",
            elementRect: nil,
            selectionRect: nil
        )
    }
}
