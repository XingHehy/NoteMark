import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

enum NotesDocumentAction: Equatable {
    case copy, copyMarkdown, text, markdown, pdf
}

enum NotesDocumentExportError: LocalizedError {
    case richTextUnavailable

    var errorDescription: String? {
        switch self {
        case .richTextUnavailable:
            "Apple Notes did not provide formatted text. Click in the note and try again."
        }
    }
}

@MainActor
enum NotesDocumentActions {
    static func perform(
        _ action: NotesDocumentAction,
        context: EditingContext,
        precomputedMarkdown: String? = nil
    ) async throws {
        let value = context.value
        if action == .copy {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            return
        }
        let directMarkdown = (action == .copyMarkdown || action == .markdown)
            ? precomputedMarkdown.flatMap { $0.isEmpty ? nil : $0 }
            : nil
        let richText = (action == .text || directMarkdown != nil) ? nil : await exportRichText(from: context)
        let exportText = richText?.string ?? value
        if action != .text && richText == nil && directMarkdown == nil {
            throw NotesDocumentExportError.richTextUnavailable
        }
        if action == .copyMarkdown {
            let content = directMarkdown ?? markdown(value: exportText, richText: richText)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(content, forType: .string)
            return
        }
        let panel = NSSavePanel()
        panel.level = .floating
        panel.collectionBehavior.insert(.canJoinAllSpaces)
        panel.title = "NoteMark"
        let title = value.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "Note"
        let safeTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").prefix(60))
        switch action {
        case .text: panel.allowedContentTypes = [.plainText]
        case .markdown: panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        case .pdf: panel.allowedContentTypes = [.pdf]
        case .copy, .copyMarkdown: return
        }
        panel.nameFieldStringValue = safeTitle.isEmpty ? "Note" : safeTitle
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch action {
        case .text:
            try value.write(to: url, atomically: true, encoding: .utf8)
        case .markdown:
            try (directMarkdown ?? markdown(value: exportText, richText: richText)).write(
                to: url, atomically: true, encoding: .utf8
            )
        case .pdf:
            try writePDF(richText ?? NSAttributedString(string: value), to: url)
        case .copy, .copyMarkdown: break
        }
    }

    private static func exportRichText(from context: EditingContext) async -> NSAttributedString? {
        let copied = await copyRichText(from: context)
        if let copied, containsTable(copied) { return copied }

        let value = context.value as NSString
        let length = value.length
        let full = NSRange(location: 0, length: length)
        if let text = AXHelpers.richText(for: full, in: context.element),
           text.string == context.value, copied == nil || containsTable(text) { return text }
        if let copied { return copied }

        for chunkSize in [2048, 512, 128] {
            let combined = NSMutableAttributedString(string: "")
            var offset = 0
            var complete = true
            while offset < length {
                let range = NSRange(location: offset, length: min(chunkSize, length - offset))
                guard let part = AXHelpers.richText(for: range, in: context.element),
                      part.string == value.substring(with: range) else {
                    complete = false
                    break
                }
                combined.append(part)
                offset = NSMaxRange(range)
            }
            if complete && combined.string == context.value { return combined }
        }
        return nil
    }

    private static func copyRichText(from context: EditingContext) async
        -> NSAttributedString? {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == context.pid,
              let clipboard = ExportClipboardSnapshot.capture() else { return nil }
        let full = NSRange(location: 0, length: (context.value as NSString).length)
        guard full.length > 0,
              AXHelpers.setSelectedRange(full, in: context.element),
              AXHelpers.range(AXHelpers.attribute(kAXSelectedTextRangeAttribute,
                                                  of: context.element)) == full else {
            _ = AXHelpers.setSelectedRange(context.selectedRange, in: context.element)
            return nil
        }
        let pasteboard = NSPasteboard.general
        let beforeCopy = pasteboard.changeCount
        var copiedChangeCount: Int?
        defer {
            _ = AXHelpers.setSelectedRange(context.selectedRange, in: context.element)
            if let copiedChangeCount {
                clipboard.restore(ifUnchangedSince: copiedChangeCount)
            }
        }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false) else {
            return nil
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(context.pid)
        up.postToPid(context.pid)
        for _ in 0..<30 {
            if pasteboard.changeCount != beforeCopy { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard pasteboard.changeCount != beforeCopy else { return nil }
        copiedChangeCount = pasteboard.changeCount
        return richText(dataForType: { pasteboard.data(forType: $0) })
    }

    static func richText(dataForType: (NSPasteboard.PasteboardType) -> Data?) -> NSAttributedString? {
        let formats: [(NSPasteboard.PasteboardType, NSAttributedString.DocumentType)] = [
            (.rtf, .rtf), (.rtfd, .rtfd), (.html, .html)
        ]
        var fallback: NSAttributedString?
        for (type, documentType) in formats {
            guard let data = dataForType(type),
                  let text = try? NSAttributedString(data: data,
                    options: [.documentType: documentType], documentAttributes: nil),
                  text.length > 0 else { continue }
            // A clipboard representation can carry styled text while omitting table cells.
            if containsTable(text) { return text }
            if fallback == nil { fallback = text }
        }
        return fallback
    }

    private static func containsTable(_ text: NSAttributedString) -> Bool {
        var found = false
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { style, _, stop in
            found = tableCell(in: style as? NSParagraphStyle) != nil
            if found { stop.pointee = true }
        }
        return found
    }

    private static func tableCell(in paragraph: NSParagraphStyle?) -> NSTextTableBlock? {
        paragraph?.textBlocks.first { $0 is NSTextTableBlock } as? NSTextTableBlock
    }

    private struct MarkdownTable {
        let source: NSTextTable
        var rows: [Int: [Int: String]] = [:]
        var rowCount = 0

        mutating func append(_ text: String, in cell: NSTextTableBlock) {
            rowCount = max(rowCount, cell.startingRow + cell.rowSpan)
            let content = text.replacingOccurrences(of: "|", with: "\\|")
                .replacingOccurrences(of: "\u{2028}", with: "<br>")
                .trimmingCharacters(in: .whitespaces)
            if let previous = rows[cell.startingRow]?[cell.startingColumn] {
                rows[cell.startingRow, default: [:]][cell.startingColumn] = previous + "<br>" + content
            } else {
                rows[cell.startingRow, default: [:]][cell.startingColumn] = content
            }
        }

        var markdown: String {
            let columns = 0..<source.numberOfColumns
            func line(_ contents: [String]) -> String {
                "| " + contents.joined(separator: " | ") + " |"
            }
            return (0..<rowCount).flatMap { index in
                let row = line(columns.map { rows[index]?[$0] ?? "" })
                return index == 0 ? [row, line(columns.map { _ in "---" })] : [row]
            }.joined(separator: "\n")
        }
    }

    static func markdown(value: String, richText: NSAttributedString?) -> String {
        guard let richText, richText.string == value else { return value }
        let headings = Dictionary(uniqueKeysWithValues:
            NotesOutline.entries(value: value, attributed: richText)
                .map { ($0.range.location, $0.level) }
        )
        var output: [String] = []
        var table: MarkdownTable?
        func flushTable() {
            guard let current = table else { return }
            if let last = output.last, !last.isEmpty { output.append("") }
            output.append(current.markdown)
            table = nil
        }
        let body = value as NSString
        var position = 0
        while position < body.length {
            var end = 0
            var contentsEnd = 0
            body.getParagraphStart(nil, end: &end, contentsEnd: &contentsEnd,
                                   for: NSRange(location: position, length: 0))
            let length = contentsEnd - position
            let line = body.substring(with: NSRange(location: position, length: length))
            let paragraph = richText.attribute(.paragraphStyle, at: position,
                                               effectiveRange: nil) as? NSParagraphStyle
            let cell = tableCell(in: paragraph)
            let list = paragraph?.textLists.last
            let listMarker = list?.marker(forItemNumber: 1) ?? ""
            let checklist = list == nil ? nil : checklistItem(in: line, marker: listMarker)
            let contentOffset = checklist?.contentOffset ?? 0
            var text = ""
            if length > contentOffset {
                let range = NSRange(location: position + contentOffset,
                                    length: length - contentOffset)
                richText.enumerateAttributes(in: range) { attributes, run, _ in
                    let content = body.substring(with: run)
                    let traits = fontTraits(attributes)
                    let strike = (attributes[.strikethroughStyle] as? NSNumber)?.intValue ?? 0
                    let marker = strike != 0 ? "~~" : ""
                    let bold = traits.contains(.boldFontMask) ? "**" : ""
                    let obliqueness = (attributes[.obliqueness] as? NSNumber)?.doubleValue ?? 0
                    let italic = traits.contains(.italicFontMask) || abs(obliqueness) > 0.001 ? "_" : ""
                    let underline = ((attributes[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0
                    let opening = marker + bold + italic + (underline ? "<u>" : "")
                    let closing = (underline ? "</u>" : "") + italic + bold + marker
                    let link: String
                    if let url = attributes[.link] as? URL {
                        link = url.absoluteString
                    } else {
                        link = attributes[.link] as? String ?? ""
                    }
                    if link.isEmpty {
                        text += opening + content + closing
                    } else {
                        text += "[" + opening + content + closing + "](" + link + ")"
                    }
                }
            }
            if let style = paragraph, list != nil {
                let prefix: String
                if let checklist {
                    prefix = checklist.checked ? "- [x] " : "- [ ] "
                } else if listMarker.rangeOfCharacter(from: .decimalDigits) != nil {
                    prefix = "1. "
                } else {
                    prefix = "- "
                }
                let content = text.trimmingCharacters(in: .whitespaces)
                text = String(repeating: "  ", count: max(0, style.textLists.count - 1))
                    + (content.isEmpty ? prefix.trimmingCharacters(in: .whitespaces)
                                       : prefix + content)
            } else if cell == nil, let level = headings[position], !line.hasPrefix("# ") {
                text = String(repeating: "#", count: level) + " " + text
            }
            if let cell {
                if table?.source !== cell.table {
                    flushTable()
                    table = MarkdownTable(source: cell.table)
                }
                table?.append(text, in: cell)
            } else {
                let followsTable = table != nil
                flushTable()
                if followsTable && !text.isEmpty { output.append("") }
                output.append(text)
            }
            position = end
        }
        flushTable()
        if value.last?.isNewline == true { output.append("") }
        return output.joined(separator: "\n")
    }

    private static func checklistItem(in line: String, marker: String)
        -> (checked: Bool, contentOffset: Int)? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
        if let symbol = trimmed.first {
            let checked = "✓✔☑✅".contains(symbol)
            let unchecked = "◦○◯☐□".contains(symbol)
            if checked || unchecked {
                let remaining = trimmed.dropFirst()
                if remaining.isEmpty || remaining.first?.isWhitespace == true {
                    let content = remaining.drop(while: { $0.isWhitespace })
                    let offset = line[..<content.startIndex].utf16.count
                    return (checked, offset)
                }
            }
        }
        if marker.contains("☑") { return (true, 0) }
        if marker.contains("☐") { return (false, 0) }
        return nil
    }

    private static func fontTraits(_ attributes: [NSAttributedString.Key: Any])
        -> NSFontTraitMask {
        if let font = attributes[.font] as? NSFont {
            return NSFontManager.shared.traits(of: font)
        }
        if let font = attributes[NSAttributedString.Key("AXFont")] as? [String: Any],
           let name = font["AXFontName"] as? String {
            var traits: NSFontTraitMask = []
            if name.localizedCaseInsensitiveContains("bold") { traits.insert(.boldFontMask) }
            if name.localizedCaseInsensitiveContains("italic") { traits.insert(.italicFontMask) }
            return traits
        }
        return []
    }

    static func writePDF(_ content: NSAttributedString, to url: URL) throws {
        guard let consumer = CGDataConsumer(url: url as CFURL) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let pdf = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let printable = NSMutableAttributedString(attributedString: content)
        printable.enumerateAttribute(NSAttributedString.Key("AXFont"),
                                     in: NSRange(location: 0, length: printable.length)) {
            value, range, _ in
            guard printable.attribute(.font, at: range.location, effectiveRange: nil) == nil,
                  let font = value as? [String: Any],
                  let size = font["AXFontSize"] as? NSNumber else { return }
            let name = font["AXFontName"] as? String ?? ""
            let resolved = NSFont(name: name, size: size.doubleValue)
                ?? NSFont.systemFont(ofSize: size.doubleValue)
            printable.addAttribute(.font, value: resolved, range: range)
        }
        let body = CGRect(x: 48, y: 48, width: page.width - 96, height: page.height - 96)
        let storage = NSTextStorage(attributedString: printable)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var offset = 0
        repeat {
            let container = NSTextContainer(size: body.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let glyphs = layout.glyphRange(for: container)
            pdf.beginPDFPage(nil)
            pdf.saveGState()
            pdf.translateBy(x: body.minX, y: body.maxY)
            pdf.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
            layout.drawBackground(forGlyphRange: glyphs, at: .zero)
            layout.drawGlyphs(forGlyphRange: glyphs, at: .zero)
            NSGraphicsContext.restoreGraphicsState()
            pdf.restoreGState()
            pdf.endPDFPage()
            guard NSMaxRange(glyphs) > offset else { break }
            offset = NSMaxRange(glyphs)
        } while offset < layout.numberOfGlyphs
        pdf.closePDF()
    }
}

@MainActor
private struct ExportClipboardSnapshot {
    let items: [NSPasteboardItem]

    static func capture() -> Self? {
        let board = NSPasteboard.general
        guard let originals = board.pasteboardItems else {
            return board.types?.isEmpty == false ? nil : Self(items: [])
        }
        var copies: [NSPasteboardItem] = []
        for original in originals {
            let copy = NSPasteboardItem()
            for type in original.types {
                guard let data = original.data(forType: type),
                      copy.setData(data, forType: type) else { return nil }
            }
            copies.append(copy)
        }
        return Self(items: copies)
    }

    func restore(ifUnchangedSince current: Int) {
        let board = NSPasteboard.general
        guard board.changeCount == current else { return }
        board.clearContents()
        if !items.isEmpty { _ = board.writeObjects(items) }
    }
}
