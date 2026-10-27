import AppKit

enum SelectionTextStyleTransform {
    enum Style: String { case underline, italic }

    static func isEnabled(_ style: Style, in text: NSAttributedString) -> Bool {
        var enabled = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, stop in
            switch style {
            case .underline:
                enabled = ((attributes[.underlineStyle] as? NSNumber)?.intValue ?? 0) & 0xFF != 0
            case .italic:
                let fontItalic = (attributes[.font] as? NSFont).map {
                    NSFontManager.shared.traits(of: $0).contains(.italicFontMask)
                } ?? false
                enabled = fontItalic || abs((attributes[.obliqueness] as? NSNumber)?.doubleValue ?? 0) > 0.001
            }
            if enabled { stop.pointee = true }
        }
        return enabled
    }

    static func toggled(_ style: Style, in source: NSAttributedString) -> (text: NSAttributedString, enabled: Bool) {
        // Clearing an existing style must also work across mixed fonts, where
        // some CJK fallback runs cannot acquire the italic font trait.
        let enable = !isEnabled(style, in: source)
        let result = NSMutableAttributedString(attributedString: source)
        let whole = NSRange(location: 0, length: result.length)
        switch style {
        case .underline:
            if enable {
                result.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: whole)
            } else {
                result.removeAttribute(.underlineStyle, range: whole)
                result.removeAttribute(.underlineColor, range: whole)
            }
        case .italic:
            source.enumerateAttribute(.font, in: whole) { value, range, _ in
                guard let font = value as? NSFont else { return }
                let replacement = enable
                    ? NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                    : NSFontManager.shared.convert(font, toNotHaveTrait: .italicFontMask)
                result.addAttribute(.font, value: replacement, range: range)
            }
            if !enable { result.removeAttribute(.obliqueness, range: whole) }
        }
        return (result, enable)
    }
}
