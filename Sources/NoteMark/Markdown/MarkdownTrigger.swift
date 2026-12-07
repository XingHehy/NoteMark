struct MarkdownTrigger: Equatable, Identifiable {
    let literal: String
    let command: FormattingCommand

    var id: String { literal }

    static let all: [MarkdownTrigger] = [
        .init(literal: "# ", command: .title),
        .init(literal: "## ", command: .heading),
        .init(literal: "### ", command: .subheading),
        .init(literal: "- ", command: .dashedList),
        .init(literal: "* ", command: .bulletedList),
        .init(literal: "1. ", command: .numberedList),
        .init(literal: "[] ", command: .checklist),
        .init(literal: "> ", command: .quote),
        .init(literal: "``` ", command: .monostyled),
        .init(literal: "*** ", command: .divider),
        .init(literal: "___ ", command: .divider)
    ]

    func matches(line: String) -> Bool {
        guard command == .divider else { return line == literal }
        guard let last = line.last, last == " " || last == "\u{00A0}" || last == "\u{3000}" else {
            return false
        }
        let marker = String(line.dropLast())
        switch literal {
        case "*** ":
            return ["***", "＊＊＊"].contains(marker)
        case "___ ":
            return ["___", "＿＿＿", "————", "——————"].contains(marker)
        default:
            return line == literal
        }
    }
}
