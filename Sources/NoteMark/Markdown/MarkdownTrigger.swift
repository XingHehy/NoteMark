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
        .init(literal: "--- ", command: .divider),
        .init(literal: "*** ", command: .divider),
        .init(literal: "___ ", command: .divider)
    ]
}
