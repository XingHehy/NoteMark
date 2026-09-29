import AppKit
import CoreGraphics
import CoreText
import Foundation
import UniformTypeIdentifiers

enum NotesDocumentAction: Equatable {
    case copy, text, markdown, pdf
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
    static func perform(_ action: NotesDocumentAction, context: EditingContext) async throws {
        let value = context.value
        if action == .copy {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            return
        }
        let richText = await copyRichText(from: context)
            ?? accessibilityRichText(from: context)
        let exportText = richText?.string ?? value
        if (action == .markdown || action == .pdf) && richText == nil {
            throw NotesDocumentExportError.richTextUnavailable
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
        case .copy: return
        }
        panel.nameFieldStringValue = safeTitle.isEmpty ? "Note" : safeTitle
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch action {
        case .text:
            try value.write(to: url, atomically: true, encoding: .utf8)
        case .markdown:
            try markdown(value: exportText, richText: richText).write(
                to: url, atomically: true, encoding: .utf8
            )
        case .pdf:
            try writePDF(richText ?? NSAttributedString(string: value), to: url)
        case .copy: break
        }
    }

    private static func accessibilityRichText(from context: EditingContext)
        -> NSAttributedString? {
        let value = context.value as NSString
        let length = value.length
        let full = NSRange(location: 0, length: length)
        if let text = AXHelpers.richText(for: full, in: context.element),
           text.string == context.value { return text }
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
        if let data = pasteboard.data(forType: .rtf),
           let text = NSAttributedString(rtf: data, documentAttributes: nil),
           !text.string.isEmpty { return text }
        if let data = pasteboard.data(forType: .rtfd),
           let text = try? NSAttributedString(data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtfd],
                documentAttributes: nil), !text.string.isEmpty { return text }
        if let data = pasteboard.data(forType: .html),
           let text = try? NSAttributedString(data: data,
                options: [.documentType: NSAttributedString.DocumentType.html],
                documentAttributes: nil), !text.string.isEmpty { return text }
        return nil
    }

    static func markdown(value: String, richText: NSAttributedString?) -> String {
        guard let richText, richText.string == value else { return value }
        let headings = Dictionary(uniqueKeysWithValues:
            NotesOutline.entries(value: value, attributed: richText)
                .map { ($0.range.location, $0.level) }
        )
        var output: [String] = []
        var position = 0
        for line in value.components(separatedBy: "\n") {
            let length = (line as NSString).length
            var text = ""
            if length > 0 {
                let range = NSRange(location: position, length: length)
                richText.enumerateAttributes(in: range) { attributes, run, _ in
                    let content = (value as NSString).substring(with: run)
                    let traits = fontTraits(attributes)
                    let strike = (attributes[.strikethroughStyle] as? NSNumber)?.intValue ?? 0
                    let marker = strike != 0 ? "~~" : ""
                    let bold = traits.contains(.boldFontMask) ? "**" : ""
                    let italic = traits.contains(.italicFontMask) ? "_" : ""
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
            let paragraph = length > 0 && position < richText.length
                ? richText.attribute(.paragraphStyle, at: position,
                                     effectiveRange: nil) as? NSParagraphStyle : nil
            if let style = paragraph, let list = style.textLists.last {
                let marker = list.marker(forItemNumber: 1)
                let prefix: String
                if marker.rangeOfCharacter(from: .decimalDigits) != nil {
                    prefix = "1. "
                } else if marker.contains("☐") || marker.contains("☑") {
                    prefix = "- [ ] "
                } else {
                    prefix = "- "
                }
                text = String(repeating: "  ", count: max(0, style.textLists.count - 1))
                    + prefix + text.trimmingCharacters(in: .whitespaces)
            } else if let level = headings[position], !line.hasPrefix("# ") {
                text = String(repeating: "#", count: level) + " " + text
            }
            output.append(text)
            position += length + 1
        }
        return output.joined(separator: "\n")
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
        let framesetter = CTFramesetterCreateWithAttributedString(printable as CFAttributedString)
        let body = CGRect(x: 48, y: 48, width: page.width - 96, height: page.height - 96)
        let path = CGPath(rect: body, transform: nil)
        var offset = 0
        repeat {
            let frame = CTFramesetterCreateFrame(
                framesetter, CFRange(location: offset, length: 0), path, nil
            )
            let visible = CTFrameGetVisibleStringRange(frame)
            pdf.beginPDFPage(nil)
            CTFrameDraw(frame, pdf)
            pdf.endPDFPage()
            guard visible.length > 0 else { break }
            offset += visible.length
        } while offset < content.length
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
