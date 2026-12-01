import AppKit
import CoreText

@MainActor
enum SelectionItalicStyle {
    static func ranges(in text: NSAttributedString) -> [NSRange] {
        var ranges: [NSRange] = []
        func append(_ range: NSRange) {
            guard range.length > 0 else { return }
            if let previous = ranges.last, NSMaxRange(previous) == range.location {
                ranges[ranges.count - 1].length += range.length
            } else {
                ranges.append(range)
            }
        }
        let value = text.string as NSString
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            if abs((attributes[.obliqueness] as? NSNumber)?.doubleValue ?? 0) > 0.001 {
                append(range)
                return
            }
            let font: NSFont
            if let native = attributes[.font] as? NSFont {
                font = native
            } else if let info = attributes[NSAttributedString.Key("AXFont")] as? [String: Any],
                      let name = info["AXFontName"] as? String {
                let namedItalic = name.localizedCaseInsensitiveContains("italic") ||
                    name.localizedCaseInsensitiveContains("oblique")
                if !name.hasPrefix("."), let resolved = NSFont(name: name, size: NSFont.systemFontSize),
                   NSFontManager.shared.traits(of: resolved).contains(.italicFontMask) {
                    font = resolved
                } else if namedItalic {
                    font = NSFontManager.shared.convert(.systemFont(ofSize: NSFont.systemFontSize),
                                                       toHaveTrait: .italicFontMask)
                } else {
                    return
                }
            } else {
                return
            }
            guard NSFontManager.shared.traits(of: font).contains(.italicFontMask) else { return }
            var start = range.location
            for upright in uprightFallbackRanges(in: value, range: range, font: font) {
                append(NSRange(location: start, length: upright.location - start))
                start = NSMaxRange(upright)
            }
            append(NSRange(location: start, length: NSMaxRange(range) - start))
        }
        return ranges
    }

    static func partialRanges(selection: NSRange, selectedText: String,
                              richText: NSAttributedString?) -> [NSRange]? {
        guard let richText, richText.length == selection.length,
              richText.string == selectedText else { return nil }
        let italic = ranges(in: richText)
        let whole = NSRange(location: 0, length: selection.length)
        guard !italic.isEmpty, italic != [whole] else { return nil }
        return italic.map { NSRange(location: selection.location + $0.location, length: $0.length) }
    }

    private static func uprightFallbackRanges(in value: NSString, range: NSRange, font: NSFont) -> [NSRange] {
        var offset = range.location
        return value.substring(with: range).compactMap { character in
            let string = String(character)
            let length = string.utf16.count
            defer { offset += length }
            guard character.isPunctuation || string.unicodeScalars.contains(where: { $0.properties.isIdeographic }) else { return nil }
            let fallback = CTFontCreateForString(font, string as CFString, CFRange(location: 0, length: length))
            guard !CTFontGetSymbolicTraits(fallback).contains(.traitItalic) else { return nil }
            return NSRange(location: offset, length: length)
        }
    }
}
