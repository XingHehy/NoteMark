import ApplicationServices
import Foundation

struct EditingContext {
    let pid: pid_t
    let element: AXUIElement
    let value: String
    let selectedRange: NSRange
    let selectedText: String
    let elementRect: CGRect?
    let windowRect: CGRect?
    let selectionRect: CGRect?

    var isInTableCell = false
    var tableSelection: NotesTableSelection? = nil

    var currentLine: String {
        let text = value as NSString
        let prefix = text.substring(to: selectedRange.location) as NSString
        let newline = prefix.range(of: "\n", options: .backwards)
        let start = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        return prefix.substring(from: start)
    }
}
