import AppKit

@main
struct SelectionTextStyleSmoke {
    @MainActor
    static func main() throws {
        let regular = NSFont(name: "PingFangSC-Regular", size: 15) ?? .systemFont(ofSize: 15)
        let bold = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 15), toHaveTrait: .boldFontMask)
        let italicBold = NSFontManager.shared.convert(bold, toHaveTrait: .italicFontMask)
        let text = NSMutableAttributedString(string: "你好aa22", attributes: [.font: regular])
        let latin = NSRange(location: 2, length: 4)
        text.addAttributes([.font: italicBold, .link: URL(string: "https://example.com")!], range: latin)
        text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                          range: NSRange(location: 2, length: 2))

        let clearedUnderline = SelectionTextStyleTransform.toggled(.underline, in: text)
        precondition(!clearedUnderline.enabled && !SelectionTextStyleTransform.isEnabled(.underline, in: clearedUnderline.text))
        precondition(clearedUnderline.text.attribute(.font, at: 2, effectiveRange: nil) as? NSFont == italicBold)
        precondition(clearedUnderline.text.attribute(.link, at: 2, effectiveRange: nil) != nil)
        let restoredUnderline = SelectionTextStyleTransform.toggled(.underline, in: clearedUnderline.text)
        precondition(restoredUnderline.enabled)
        precondition(SelectionTextStyleTransform.isEnabled(.underline, in: restoredUnderline.text))

        let clearedItalic = SelectionTextStyleTransform.toggled(.italic, in: text)
        precondition(!clearedItalic.enabled && !SelectionTextStyleTransform.isEnabled(.italic, in: clearedItalic.text))
        let resultingFont = clearedItalic.text.attribute(.font, at: 2, effectiveRange: nil) as! NSFont
        precondition(NSFontManager.shared.traits(of: resultingFont).contains(.boldFontMask))
        precondition(clearedItalic.text.attribute(.underlineStyle, at: 2, effectiveRange: nil) != nil)
        precondition(clearedItalic.text.string == text.string)

        let rtf = try clearedItalic.text.data(from: NSRange(location: 0, length: text.length),
                                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let decoded = NSAttributedString(rtf: rtf, documentAttributes: nil)!
        precondition(decoded.string == text.string && !SelectionTextStyleTransform.isEnabled(.italic, in: decoded))
        precondition(decoded.attribute(.link, at: 2, effectiveRange: nil) != nil)
        precondition(SelectionTextStyleTransform.isEnabled(.underline, in: decoded))

        let oblique = NSAttributedString(string: "aa", attributes: [.font: regular, .obliqueness: 0.2])
        let clearedOblique = SelectionTextStyleTransform.toggled(.italic, in: oblique)
        precondition(!clearedOblique.enabled && clearedOblique.text.attribute(.obliqueness, at: 0, effectiveRange: nil) == nil)

        let file = FileWrapper(regularFileWithContents: Data("attachment contents".utf8))
        file.preferredFilename = "example.txt"
        let attached = NSMutableAttributedString(attributedString: text)
        attached.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: file)))
        let transformedAttachment = SelectionTextStyleTransform.toggled(.underline, in: attached).text
        let rtfd = try transformedAttachment.data(from: NSRange(location: 0, length: attached.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        let restoredAttachment = try NSAttributedString(data: rtfd,
            options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        let attachment = restoredAttachment.attribute(.attachment, at: restoredAttachment.length - 1,
                                                      effectiveRange: nil) as! NSTextAttachment
        precondition(restoredAttachment.string == attached.string)
        precondition(attachment.fileWrapper?.regularFileContents == file.regularFileContents)
        print("Mixed CJK/Latin toggles, other styles, links, RTF and attachment RTFD round-trips passed.")
    }
}
