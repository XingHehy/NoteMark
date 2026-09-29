import Foundation

enum InlineStyle: String, CaseIterable, Hashable, Identifiable {
    case bold
    case italic
    case strikethrough
    case highlight

    var id: String { rawValue }

    var marker: String {
        switch self {
        case .bold: "**"
        case .italic: "_"
        case .strikethrough: "~~"
        case .highlight: "=="
        }
    }

    var example: String {
        switch self {
        case .bold: "**bold**"
        case .italic: "_italic_"
        case .strikethrough: "~~strike~~"
        case .highlight: "==highlight=="
        }
    }
}

struct InlineMarkdownTrigger: Equatable {
    let style: InlineStyle
    let fullRange: NSRange
    let contentRange: NSRange
    let content: String

    static func match(in value: String, caret: Int, enabledStyles: Set<InlineStyle>) -> Self? {
        let text = value as NSString
        guard caret >= 0, caret <= text.length else { return nil }
        let prefix = text.substring(to: caret) as NSString
        let newline = prefix.range(of: "\n", options: .backwards)
        let lineStart = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        let line = prefix.substring(from: lineStart) as NSString

        for style in InlineStyle.allCases where enabledStyles.contains(style) {
            let marker = style.marker
            let markerLength = (marker as NSString).length
            guard line.hasSuffix(marker), line.length > markerLength * 2 else { continue }
            let closingStart = line.length - markerLength
            guard !isEscaped(at: closingStart, in: line) else { continue }

            let opener = line.range(of: marker, options: .backwards,
                                    range: NSRange(location: 0, length: closingStart))
            guard opener.location != NSNotFound,
                  !isEscaped(at: opener.location, in: line) else { continue }

            let innerStart = NSMaxRange(opener)
            let content = line.substring(with: NSRange(location: innerStart,
                                                       length: closingStart - innerStart))
            guard let first = content.first, let last = content.last,
                  !first.isWhitespace, !last.isWhitespace else { continue }

            // A lone underscore inside an identifier is ordinary text.
            if style == .italic, opener.location > 0 {
                let before = line.substring(to: opener.location).last
                if before?.isLetter == true || before?.isNumber == true || before == "_" {
                    continue
                }
            }

            let contentRange = NSRange(location: lineStart + innerStart,
                                       length: closingStart - innerStart)
            let fullRange = NSRange(location: lineStart + opener.location,
                                    length: NSMaxRange(opener) - opener.location +
                                        contentRange.length + markerLength)
            return Self(style: style, fullRange: fullRange,
                        contentRange: contentRange, content: content)
        }
        return nil
    }

    private static func isEscaped(at location: Int, in text: NSString) -> Bool {
        var cursor = location
        while cursor > 0 && text.character(at: cursor - 1) == 0x5C {
            cursor -= 1
        }
        return (location - cursor) % 2 == 1
    }
}
