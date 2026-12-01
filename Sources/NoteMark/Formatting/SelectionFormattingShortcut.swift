import CoreGraphics

extension SelectionPaletteAction {
    var selectionShortcut: (CGKeyCode, CGEventFlags)? {
        switch self {
        case .bold: (0x0B, .maskCommand)
        case .underline: (0x20, .maskCommand)
        case .title: FormattingCommand.title.shortcut
        case .heading: FormattingCommand.heading.shortcut
        case .subheading: FormattingCommand.subheading.shortcut
        case .body: (0x0B, [.maskCommand, .maskShift])
        case .monostyled: FormattingCommand.monostyled.shortcut
        case .bulletedList: FormattingCommand.bulletedList.shortcut
        case .dashedList: FormattingCommand.dashedList.shortcut
        case .numberedList: FormattingCommand.numberedList.shortcut
        case .checklist: FormattingCommand.checklist.shortcut
        case .quote: FormattingCommand.quote.shortcut
        default: nil
        }
    }

    func selectionKeyEvents(source: CGEventSource?) -> (down: CGEvent, up: CGEvent)? {
        guard let (key, flags) = selectionShortcut,
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return nil }
        down.flags = flags
        up.flags = flags
        return (down, up)
    }
}
