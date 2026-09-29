import AppKit
import ApplicationServices
import Foundation

struct NotesOutlineEntry: Identifiable {
    let id: Int
    let title: String
    let range: NSRange
    let level: Int
}

@MainActor
enum NotesOutline {
    private struct FontInfo {
        let size: Double
        let name: String
    }

    private struct Line {
        let title: String
        let range: NSRange
        let font: FontInfo?
    }

    static func entries(in context: EditingContext) -> [NotesOutlineEntry] {
        let length = (context.value as NSString).length
        guard length > 0 else { return [] }
        let whole = AXHelpers.richText(
            for: NSRange(location: 0, length: length), in: context.element
        )
        let all = whole?.string == context.value ? whole : nil
        var cachedRange = NSRange(location: 0, length: 0)
        var cachedFragment: NSAttributedString?
        return parse(context.value) { position, lineLength in
            if let all, position < all.length {
                return fontInfo(in: all, at: position)
            }
            // Notes can reject a full-note range while accepting smaller chunks.
            if !NSLocationInRange(position, cachedRange) {
                cachedRange = NSRange(location: position, length: min(2048, length - position))
                cachedFragment = AXHelpers.richText(for: cachedRange, in: context.element)
            }
            if let cachedFragment, position - cachedRange.location < cachedFragment.length {
                return fontInfo(in: cachedFragment, at: position - cachedRange.location)
            }
            let range = NSRange(location: position, length: max(1, min(lineLength, 128)))
            guard let fragment = AXHelpers.richText(for: range, in: context.element) else {
                return nil
            }
            return fontInfo(in: fragment, at: 0)
        }
    }

    static func entries(value: String, attributed: NSAttributedString?) -> [NotesOutlineEntry] {
        parse(value) { position, _ in
            guard let attributed, position < attributed.length else { return nil }
            return fontInfo(in: attributed, at: position)
        }
    }

    private static func parse(_ value: String,
                              fontAt: (Int, Int) -> FontInfo?) -> [NotesOutlineEntry] {
        var lines: [Line] = []
        var position = 0
        for raw in value.components(separatedBy: "\n") {
            let ns = raw as NSString
            let lineLength = ns.length
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let leading = ns.rangeOfCharacter(from: .whitespacesAndNewlines.inverted)
                let start = position + (leading.location == NSNotFound ? 0 : leading.location)
                lines.append(Line(title: trimmed,
                                  range: NSRange(location: position, length: lineLength),
                                  font: fontAt(start, max(1, lineLength - (start - position)))))
            }
            position += lineLength + 1
        }

        var sizeWeights: [Int: Int] = [:]
        for line in lines {
            if let size = line.font?.size {
                sizeWeights[Int(size.rounded()), default: 0] += max(line.title.utf16.count, 1)
            }
        }
        let bodySize = Double(sizeWeights.max(by: { $0.value < $1.value })?.key ?? 14)
        let hasSmallerText = sizeWeights.keys.contains { Double($0) < bodySize - 1 }
        let headingSizes = sizeWeights.keys.filter { Double($0) >= bodySize + 1.5 }
            .sorted(by: >)

        let headings = lines.compactMap { line -> NotesOutlineEntry? in
            let title = line.title
            let markdownLevel = title.prefix { $0 == "#" }.count
            if (1...3).contains(markdownLevel), title.dropFirst(markdownLevel).first == " " {
                return NotesOutlineEntry(id: line.range.location,
                                         title: String(title.dropFirst(markdownLevel + 1)),
                                         range: line.range, level: markdownLevel)
            }
            guard let font = line.font, title.count <= 90 else { return nil }
            if font.size >= bodySize + 1.5 {
                let level = min((headingSizes.firstIndex(of: Int(font.size.rounded())) ?? 0) + 1, 3)
                return NotesOutlineEntry(id: line.range.location, title: title,
                                         range: line.range, level: level)
            }
            // A note containing only a native title has no body font to compare against.
            if lines.count == 1, !hasSmallerText, font.size >= 18,
               font.name.localizedCaseInsensitiveContains("bold") {
                return NotesOutlineEntry(id: line.range.location, title: title,
                                         range: line.range, level: 1)
            }
            return nil
        }
        if !headings.isEmpty { return headings }
        // The first nonempty line is still a useful top-level entry when Notes
        // exposes only plain text or the note has no formatted headings.
        guard let first = lines.first else { return [] }
        return [NotesOutlineEntry(id: first.range.location, title: first.title,
                                  range: first.range, level: 1)]
    }

    private static func fontInfo(in text: NSAttributedString, at index: Int) -> FontInfo? {
        guard index >= 0, index < text.length else { return nil }
        let attributes = text.attributes(at: index, effectiveRange: nil)
        if let font = attributes[.font] as? NSFont {
            return FontInfo(size: font.pointSize, name: font.fontName)
        }
        // These are the string values of the AX font dictionary constants.
        let axKey = NSAttributedString.Key("AXFont")
        guard let dictionary = attributes[axKey] as? [String: Any],
              let size = dictionary["AXFontSize"] as? NSNumber else { return nil }
        let name = dictionary["AXFontName"] as? String ?? ""
        return FontInfo(size: size.doubleValue, name: name)
    }
}
