import AppKit
import ApplicationServices

enum SelectionFormatState: Equatable {
    case active, mixed
}

@MainActor
enum SelectionFormatStateReader {
    static func states(in samples: [NSAttributedString]) -> [SelectionPaletteAction: SelectionFormatState] {
        var states: [SelectionPaletteAction: SelectionFormatState] = [:]
        for text in samples {
            let string = text.string as NSString
            let whole = NSRange(location: 0, length: text.length)
            func contentLength(_ range: NSRange) -> Int {
                string.substring(with: range).unicodeScalars.reduce(into: 0) {
                    if !CharacterSet.newlines.contains($1) { $0 += $1.utf16.count }
                }
            }
            let total = contentLength(whole)
            guard total > 0 else { continue }

            var lengths: [SelectionPaletteAction: Int] = [:]
            text.enumerateAttributes(in: whole) { attributes, range, _ in
                let length = contentLength(range)
                guard length > 0 else { return }
                for action in actions(for: attributes) { lengths[action, default: 0] += length }
            }
            lengths[.italic] = SelectionItalicStyle.ranges(in: text)
                .reduce(0) { $0 + contentLength($1) }

            for (action, length) in lengths where length > 0 {
                if length == total { states[action] = .active }
                else if states[action] == nil { states[action] = .mixed }
            }
        }
        return states
    }

    private static func actions(for attributes: [NSAttributedString.Key: Any]) -> [SelectionPaletteAction] {
        var actions: [SelectionPaletteAction] = []
        let axFont = attributes[NSAttributedString.Key("AXFont")] as? [String: Any]
        if let font = attributes[.font] as? NSFont {
            if NSFontManager.shared.traits(of: font).contains(.boldFontMask) { actions.append(.bold) }
            if font.isFixedPitch { actions.append(.monostyled) }
        } else if let name = axFont?["AXFontName"] as? String {
            if name.localizedCaseInsensitiveContains("bold") { actions.append(.bold) }
            if !name.hasPrefix("."), NSFont(name: name, size: NSFont.systemFontSize)?.isFixedPitch == true {
                actions.append(.monostyled)
            }
        }

        let underline = [NSAttributedString.Key.underlineStyle, .init("AXUnderline")]
        if underline.contains(where: { ((attributes[$0] as? NSNumber)?.intValue ?? 0) & 0xff != 0 }) {
            actions.append(.underline)
        }
        let strike = [NSAttributedString.Key.strikethroughStyle, .init("AXStrikethrough")]
        if strike.contains(where: { (attributes[$0] as? NSNumber)?.intValue ?? 0 != 0 }) {
            actions.append(.strikethrough)
        }
        if let background = attributes[.backgroundColor] as? NSColor, background.alphaComponent > 0 {
            actions.append(.highlight)
        } else if let value = attributes[.init("AXBackgroundColor")],
                  CFGetTypeID(value as CFTypeRef) == CGColor.typeID,
                  (value as! CGColor).alpha > 0 {
            actions.append(.highlight)
        }

        if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
            switch paragraph.headerLevel {
            case 1: actions.append(.title)
            case 2: actions.append(.heading)
            case 3: actions.append(.subheading)
            default: break
            }
            if let list = paragraph.textLists.last { actions.append(listAction(list)) }
        }
        return actions
    }

    private static func listAction(_ list: NSTextList) -> SelectionPaletteAction {
        let marker = list.marker(forItemNumber: 1).trimmingCharacters(in: .whitespacesAndNewlines)
        if list.markerFormat == .check || list.markerFormat == .box ||
            marker.contains(where: { "☑☐✓✔".contains($0) }) { return .checklist }
        if list.markerFormat == .hyphen || marker == "-" || marker == "–" { return .dashedList }
        return list.isOrdered ? .numberedList : .bulletedList
    }
}

// AX returns independent attributed snapshots. Copy them before handing them to the UI.
struct SelectionFormatSamples: @unchecked Sendable {
    struct Request: @unchecked Sendable {
        let element: AXUIElement
        let range: NSRange
        let text: String
        let includeRTF: Bool

        init(element: AXUIElement, range: NSRange, text: String, includeRTF: Bool = true) {
            self.element = element
            self.range = range
            self.text = text
            self.includeRTF = includeRTF
        }

        func read() -> SelectionFormatSamples {
            _ = AXUIElementSetMessagingTimeout(element, 0.08)
            defer { _ = AXUIElementSetMessagingTimeout(element, 0) }
            let direct = AXHelpers.attributedString(for: range, in: element)
            let rtf = includeRTF ? AXHelpers.rtf(for: range, in: element) : nil
            let samples = [direct, rtf].compactMap { sample -> NSAttributedString? in
                guard let sample, sample.length == range.length, sample.string == text else { return nil }
                return NSAttributedString(attributedString: sample)
            }
            return SelectionFormatSamples(values: samples)
        }
    }

    let values: [NSAttributedString]
}
