import CoreGraphics

enum FormattingCommand: String, CaseIterable, Hashable, Identifiable {
    case title
    case heading
    case subheading
    case dashedList
    case bulletedList
    case numberedList
    case checklist
    case quote
    case monostyled
    case divider

    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: "Title"
        case .heading: "Heading"
        case .subheading: "Subheading"
        case .dashedList: "Dashed List"
        case .bulletedList: "Bulleted List"
        case .numberedList: "Numbered List"
        case .checklist: "Checklist"
        case .quote: "Block Quote"
        case .monostyled: "Monostyled"
        case .divider: "Divider Line"
        }
    }

    // Apple Notes' native Edit Notes shortcuts. Virtual key codes are ANSI key positions.
    var shortcut: (keyCode: CGKeyCode, flags: CGEventFlags) {
        let commandShift: CGEventFlags = [.maskCommand, .maskShift]
        switch self {
        case .title: return (0x11, commandShift)        // T
        case .heading: return (0x04, commandShift)      // H
        case .subheading: return (0x26, commandShift)   // J
        case .dashedList: return (0x1C, commandShift)   // 8
        case .bulletedList: return (0x1A, commandShift) // 7
        case .numberedList: return (0x19, commandShift) // 9
        case .checklist: return (0x25, commandShift)    // L
        case .quote: return (0x27, [.maskCommand])      // '
        case .monostyled: return (0x2E, commandShift)   // M
        case .divider: return (0x25, [.maskCommand])     // L
        }
    }
}
