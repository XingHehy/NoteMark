import ApplicationServices
import Foundation

@main
struct NotesCommandsSmoke {
    static func main() {
        assert(NotesMention.query(in: "@") == "")
        assert(NotesMention.query(in: "Compare @report") == "report")
        assert(NotesMention.query(in: "mail@example.com") == nil)
        assert(NotesMention.query(in: "Compare @first\nthen") == nil)
        assert(NotesMention.removingQuery(from: "Compare @report") == "Compare ")
        assert(NotesMention.query(in: "Compare @first @second") == "second")

        let element = AXUIElementCreateApplication(getpid())
        for command in SlashCommand.allCases {
            let value = "Title\n\(command.rawValue)"
            let context = EditingContext(
                pid: getpid(), element: element, value: value,
                selectedRange: NSRange(location: (value as NSString).length, length: 0),
                selectedText: "", elementRect: nil, windowRect: nil, selectionRect: nil
            )
            var engine = SlashCommandEngine()
            assert(engine.observe(context) == nil)
            Thread.sleep(forTimeInterval: 0.23)
            assert(engine.observe(context) == command)
            assert(engine.observe(context) == nil)
        }
        print("Passed: slash commands and repeated note mentions")
    }
}
