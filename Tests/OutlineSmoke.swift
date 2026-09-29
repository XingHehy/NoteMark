import AppKit
import Foundation
import PDFKit

@main
enum OutlineSmoke {
    @MainActor static func main() {
        let value = "Project\nParagraph text goes here and here.\nSection\nMore body words here."
        let text = NSMutableAttributedString(string: value)
        let ns = value as NSString
        func font(_ line: String, size: Double, name: String) {
            text.addAttribute(NSAttributedString.Key("AXFont"),
                              value: ["AXFontSize": NSNumber(value: size), "AXFontName": name],
                              range: ns.range(of: line))
        }
        font("Project", size: 26, name: "HelveticaNeue-Bold")
        font("Paragraph text goes here and here.", size: 14, name: "HelveticaNeue")
        font("Section", size: 20, name: "HelveticaNeue-Bold")
        font("More body words here.", size: 14, name: "HelveticaNeue")
        let headings = NotesOutline.entries(value: value, attributed: text)
        precondition(headings.map(\.title) == ["Project", "Section"])
        precondition(headings.map(\.level) == [1, 2])
        let markdown = NotesOutline.entries(value: "# One\n## Two\nBody", attributed: nil)
        precondition(markdown.map(\.title) == ["One", "Two"])
        let loneTitle = NSAttributedString(
            string: "Only title",
            attributes: [NSAttributedString.Key("AXFont"):
                ["AXFontSize": NSNumber(value: 26), "AXFontName": "HelveticaNeue-Bold"]]
        )
        precondition(NotesOutline.entries(value: "Only title", attributed: loneTitle)
            .map(\.title) == ["Only title"])
        precondition(NotesOutline.entries(value: "Plain note\nBody text", attributed: nil)
            .map(\.title) == ["Plain note"])
        let exported = NotesDocumentActions.markdown(value: value, richText: text)
        precondition(exported.contains("# **Project**"))
        precondition(exported.contains("## **Section**"))
        precondition(NotesDocumentActions.markdown(value: value, richText: nil) == value)
        let native = NSMutableAttributedString(string: value)
        native.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 26),
                            range: ns.range(of: "Project"))
        native.addAttribute(.font, value: NSFont.systemFont(ofSize: 14),
                            range: NSRange(location: 8, length: native.length - 8))
        let rtf = try! native.data(from: NSRange(location: 0, length: native.length),
                                   documentAttributes: [.documentType:
                                       NSAttributedString.DocumentType.rtf])
        let restored = NSAttributedString(rtf: rtf, documentAttributes: nil)!
        precondition(NotesDocumentActions.markdown(value: value, richText: restored)
            .contains("**Project**"))
        let listText = NSMutableAttributedString(string: "Item")
        let listStyle = NSMutableParagraphStyle()
        listStyle.textLists = [NSTextList(markerFormat: .decimal, options: 0)]
        listText.addAttribute(.paragraphStyle, value: listStyle,
                              range: NSRange(location: 0, length: listText.length))
        precondition(NotesDocumentActions.markdown(value: "Item", richText: listText)
            .hasPrefix("1. Item"))
        let tasks = "✓\t审核psa_clip_v8\n◦\n普通项目"
        let taskText = NSMutableAttributedString(string: tasks)
        let taskStyle = NSMutableParagraphStyle()
        taskStyle.textLists = [NSTextList(markerFormat: .disc, options: 0)]
        taskText.addAttribute(.paragraphStyle, value: taskStyle,
                              range: NSRange(location: 0, length: taskText.length))
        let taskMarkdown = NotesDocumentActions.markdown(value: tasks, richText: taskText)
        precondition(taskMarkdown == "- [x] 审核psa_clip_v8\n- [ ]\n- 普通项目")
        let taskRTF = try! taskText.data(
            from: NSRange(location: 0, length: taskText.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let restoredTasks = NSAttributedString(rtf: taskRTF, documentAttributes: nil)!
        precondition(NotesDocumentActions.markdown(
            value: restoredTasks.string, richText: restoredTasks
        ).contains("- [x] 审核psa_clip_v8"))
        let pdfURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("notemark-outline-smoke.pdf")
        try! NotesDocumentActions.writePDF(restored, to: pdfURL)
        let pdfPage = PDFDocument(url: pdfURL)?.page(at: 0)
        precondition(pdfPage?.string?.contains("Project") == true)
        let exportedFont = pdfPage?.attributedString?.attribute(
            .font, at: 0, effectiveRange: nil
        ) as? NSFont
        precondition(exportedFont?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        try? FileManager.default.removeItem(at: pdfURL)
        print("Passed: headings, Markdown/RTF styling and PDF export")
    }
}
