import AppKit

@main
struct SelectionTextStyleSmoke {
    @MainActor
    static func main() {
        let sample = "你好hello123！%"
        let regular = NSFont.systemFont(ofSize: 15)
        let italic = NSFontManager.shared.convert(regular, toHaveTrait: .italicFontMask)
        let latin = NSRange(location: 2, length: 8)
        let selection = NSRange(location: 17, length: sample.utf16.count)

        let text = NSMutableAttributedString(string: sample, attributes: [.font: regular])
        precondition(SelectionItalicStyle.partialRanges(selection: selection, selectedText: sample, richText: text) == nil)
        precondition(SelectionItalicStyle.partialRanges(selection: selection, selectedText: sample, richText: nil) == nil)
        text.addAttribute(.font, value: italic, range: latin)
        let partial = SelectionItalicStyle.partialRanges(selection: selection, selectedText: sample, richText: text)
        precondition(partial == [NSRange(location: 19, length: 8)])
        precondition(SelectionItalicStyle.partialRanges(selection: selection, selectedText: "different", richText: text) == nil)

        let checklist = "路线需要在地图内，如 vehicle_1782778449，需要跳过生成"
        let range = NSRange(location: 40, length: checklist.utf16.count)
        let paragraph = NSMutableParagraphStyle()
        paragraph.textLists = [NSTextList(markerFormat: .circle, options: 0)]
        let rich = NSAttributedString(string: checklist, attributes: [.font: regular, .paragraphStyle: paragraph])
        precondition(SelectionItalicStyle.partialRanges(selection: range, selectedText: checklist, richText: rich) == nil)

        let action = SelectionPaletteAction.italic
        precondition(action.isFormat && action.selectionShortcut == nil)
        let menuStyle = NotesHighlightAction.Style(rawValue: action.rawValue)
        precondition(menuStyle == .italic)
        precondition(menuStyle?.labels == ["italic", "斜体", "斜體"])

        let formatted = NSMutableAttributedString(string: "hello123\n", attributes: [.font: regular])
        let content = NSRange(location: 0, length: 8)
        let half = NSRange(location: 0, length: 4)
        let boldItalic = NSFontManager.shared.convert(italic, toHaveTrait: .boldFontMask)
        formatted.addAttribute(.font, value: boldItalic, range: half)
        formatted.addAttribute(.underlineStyle, value: 1, range: content)
        formatted.addAttribute(.backgroundColor, value: NSColor.systemYellow, range: half)
        let ax = NSMutableAttributedString(string: formatted.string)
        ax.addAttribute(.init("AXStrikethrough"), value: true, range: content)
        let states = SelectionFormatStateReader.states(in: [ax, formatted])
        precondition(states[.bold] == .mixed && states[.italic] == .mixed)
        precondition(states[.underline] == .active && states[.strikethrough] == .active)
        precondition(states[.highlight] == .mixed)

        let checklistStyle = NSMutableParagraphStyle()
        checklistStyle.textLists = [NSTextList(markerFormat: .check, options: 0)]
        let listText = NSAttributedString(string: checklist, attributes: [.paragraphStyle: checklistStyle])
        precondition(SelectionFormatStateReader.states(in: [listText]) == [.checklist: .active])
        let headingStyle = NSMutableParagraphStyle()
        headingStyle.headerLevel = 2
        let heading = NSAttributedString(string: "Heading", attributes: [.paragraphStyle: headingStyle])
        precondition(SelectionFormatStateReader.states(in: [heading]) == [.heading: .active])
        print("Native Italic menu routing, mixed selections and observed format states passed.")
    }
}
