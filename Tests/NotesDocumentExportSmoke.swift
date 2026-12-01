import AppKit
import PDFKit

@main
struct NotesDocumentExportSmoke {
    @MainActor
    static func main() throws {
        let table = NSTextTable()
        table.numberOfColumns = 2
        table.collapsesBorders = true
        let document = NSMutableAttributedString(string: "Before\n")
        for (row, cells) in [["Name", "Value"], ["项目", "A | B"], ["Empty", ""]].enumerated() {
            for (column, content) in cells.enumerated() {
                let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1,
                                            startingColumn: column, columnSpan: 1)
                cell.setWidth(4, type: .absoluteValueType, for: .padding)
                cell.setWidth(2, type: .absoluteValueType, for: .border)
                cell.setBorderColor(.red)
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [cell]
                document.append(NSAttributedString(string: content + "\n", attributes: [.paragraphStyle: paragraph]))
            }
        }
        document.append(NSAttributedString(string: "After"))
        let whole = NSRange(location: 0, length: document.length)
        let rtfd = try document.data(from: whole,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        let flat = NSAttributedString(string: document.string)
        let rtf = try flat.data(from: NSRange(location: 0, length: flat.length),
                                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let representations: [NSPasteboard.PasteboardType: Data] = [.rtf: rtf, .rtfd: rtfd]
        let rich = NotesDocumentActions.richText { representations[$0] }!
        let markdown = NotesDocumentActions.markdown(value: rich.string, richText: rich)
        precondition(markdown.contains("\n\n| Name | Value |\n| --- | --- |\n"), markdown)
        precondition(markdown.contains("| A \\| B |"), markdown)
        precondition(markdown.contains("| Empty |  |\n\nAfter"), markdown)
        precondition(markdown.contains("项目"), markdown)
        let paragraphs = NSAttributedString(string: "# Heading\n\n\nBody\n\n")
        precondition(NotesDocumentActions.markdown(value: paragraphs.string, richText: paragraphs) == paragraphs.string)

        let content = NSMutableAttributedString(attributedString: rich)
        for index in 0..<110 {
            content.append(NSAttributedString(string: "\nParagraph \(index + 1) end"))
        }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let url = directory.appendingPathComponent("notes-document-export.pdf")
        try NotesDocumentActions.writePDF(content, to: url)
        let pdf = PDFDocument(url: url)!
        precondition(pdf.pageCount > 1)
        let firstPage = pdf.page(at: 0)!
        let name = pdf.findString("Name")[0].bounds(for: firstPage)
        let value = pdf.findString("Value")[0].bounds(for: firstPage)
        precondition(abs(name.minY - value.minY) < 2 && name.maxX < value.minX,
                     "Expected the first row to have two aligned columns")
        precondition(pdf.page(at: pdf.pageCount - 1)?.string?.contains("Paragraph 110 end") == true)

        let page = firstPage.pageRef!
        let bitmap = CGContext(data: nil, width: 595, height: 842, bitsPerComponent: 8,
                               bytesPerRow: 595 * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.setFillColor(CGColor.white)
        bitmap.fill(CGRect(x: 0, y: 0, width: 595, height: 842))
        bitmap.drawPDFPage(page)
        let pixels = bitmap.data!.assumingMemoryBound(to: UInt8.self)
        let redPixels = stride(from: 0, to: bitmap.bytesPerRow * bitmap.height, by: 4).count {
            pixels[$0] > 200 && pixels[$0 + 1] < 60 && pixels[$0 + 2] < 60
        }
        precondition(redPixels > 100, "Expected the PDF to render table borders, found \(redPixels) red pixels")
        print("Clipboard table fallback, Markdown table and escaped pipes, and paginated PDF with borders passed.")
    }
}
