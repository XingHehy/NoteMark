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
        let inlineText = makeContext("Hello [] ", caret: 9)
        precondition(engine.observe(inlineText, enabledCommands: enabled) == nil)
        precondition(engine.observe(inlineText, enabledCommands: enabled) == nil)

        let selected = makeContext("[] ", caret: 2, length: 1)
        precondition(engine.observe(selected, enabledCommands: enabled) == nil)

        let disabled = enabled.subtracting([.checklist])
        let checklist = makeContext("[] ", caret: 3)
        precondition(engine.observe(checklist, enabledCommands: disabled) == nil)
        precondition(engine.observe(checklist, enabledCommands: disabled) == nil)

        let dividerMarkers: Set<String> = ["*** ", "___ "]
        for marker in dividerMarkers {
            let context = makeContext(marker, caret: (marker as NSString).length)
            var disabledEngine = MarkdownTriggerEngine()
            let others = dividerMarkers.subtracting([marker])
            precondition(disabledEngine.observe(
                context, enabledCommands: enabled, enabledDividerMarkers: others
            ) == nil)
            precondition(disabledEngine.observe(
                context, enabledCommands: enabled, enabledDividerMarkers: others
            ) == nil)
            var enabledEngine = MarkdownTriggerEngine()
            precondition(enabledEngine.observe(
                context, enabledCommands: enabled, enabledDividerMarkers: [marker]
            ) == nil)
            precondition(enabledEngine.observe(
                context, enabledCommands: enabled, enabledDividerMarkers: [marker]
            )?.command == .divider)
        }

        let dividerVariantGroups: [(canonical: String, inputs: [String])] = [
            ("___ ", ["___ ", "＿＿＿ ", "———— ", "—————— "]),
            ("*** ", ["*** ", "＊＊＊ ", "＊＊＊\u{3000}"])
        ]
        for group in dividerVariantGroups {
            let others = dividerMarkers.subtracting([group.canonical])
            for input in group.inputs {
                let context = makeContext(input, caret: (input as NSString).length)
                var disabledEngine = MarkdownTriggerEngine()
                precondition(disabledEngine.observe(
                    context, enabledCommands: enabled, enabledDividerMarkers: others
                ) == nil)
                precondition(disabledEngine.observe(
                    context, enabledCommands: enabled, enabledDividerMarkers: others
                ) == nil)

                var enabledEngine = MarkdownTriggerEngine()
                precondition(enabledEngine.observe(
                    context, enabledCommands: enabled, enabledDividerMarkers: [group.canonical]
                ) == nil)
                let matched = enabledEngine.observe(
                    context, enabledCommands: enabled, enabledDividerMarkers: [group.canonical]
                )
                precondition(matched?.literal == group.canonical && matched?.command == .divider,
                             "Expected \(group.canonical) for \(input.debugDescription)")
            }
        }
        for nonDivider in ["— ", "—— ", "--- ", "—- "] {
            let context = makeContext(nonDivider, caret: (nonDivider as NSString).length)
            var nonDividerEngine = MarkdownTriggerEngine()
            precondition(nonDividerEngine.observe(context, enabledCommands: enabled) == nil)
            precondition(nonDividerEngine.observe(context, enabledCommands: enabled) == nil)
        }

        let inlineStyles = Set(InlineStyle.allCases)
        let examples: [(String, InlineStyle, String)] = [
            ("**bold**", .bold, "bold"),
            ("_italic_", .italic, "italic"),
            ("~~strike~~", .strikethrough, "strike"),
            ("==highlight==", .highlight, "highlight")
        ]
        for (markup, style, content) in examples {
            let value = "你好😀 " + markup
            let caret = (value as NSString).length
            let context = makeContext(value, caret: caret)
            let trigger = InlineMarkdownTrigger.match(
                in: value, caret: caret, enabledStyles: inlineStyles
            )
            precondition(trigger?.style == style)
            precondition(trigger?.content == content)
            precondition((value as NSString).substring(with: trigger!.fullRange) == markup)
            precondition((value as NSString).substring(with: trigger!.contentRange) == content)

            var inlineEngine = InlineMarkdownEngine()
            precondition(inlineEngine.observe(context, enabledStyles: inlineStyles) == nil)
            precondition(inlineEngine.observe(context, enabledStyles: inlineStyles) == trigger)
            inlineEngine.suppress(context, trigger: trigger!)
            precondition(inlineEngine.observe(context, enabledStyles: inlineStyles) == nil)
        }

        func inline(_ value: String) -> InlineMarkdownTrigger? {
            InlineMarkdownTrigger.match(in: value, caret: (value as NSString).length,
                                        enabledStyles: inlineStyles)
        }
        precondition(inline("`code`") == nil)
        precondition(InlineMarkdownTrigger.match(
            in: "==highlight==", caret: 13,
            enabledStyles: inlineStyles.subtracting([.highlight])
        ) == nil)
        precondition(inline("hello_world_") == nil)
        precondition(inline("** bold**") == nil)
        precondition(inline(#"\**bold**"#) == nil)
        precondition(inline("**bold**") != nil)
        precondition(InlineMarkdownTrigger.match(
            in: "**bold**", caret: 8, enabledStyles: [.italic]
        ) == nil)
        var selectedInlineEngine = InlineMarkdownEngine()
        precondition(selectedInlineEngine.observe(
            makeContext("**bold**", caret: 6, length: 2), enabledStyles: inlineStyles
        ) == nil)

        print("Passed: nine paragraph triggers, three configurable dividers, four font styles, UTF-16 and suppression")
    }

    private static func makeContext(_ value: String, caret: Int, length: Int = 0) -> EditingContext {
        EditingContext(
            pid: 1,
            element: AXUIElementCreateSystemWide(),
            value: value,
            selectedRange: NSRange(location: caret, length: length),
            selectedText: "",
            elementRect: nil,
            windowRect: nil,
            selectionRect: nil
        )
    }
}
