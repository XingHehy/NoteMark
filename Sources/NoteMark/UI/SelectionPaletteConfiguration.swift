import Combine
import Foundation

enum SelectionPaletteAction: String, CaseIterable, Identifiable, Codable {
    case bold, italic, underline, strikethrough, highlight
    case title, heading, subheading, body, monostyled
    case bulletedList, dashedList, numberedList, checklist, quote
    case explain, rewrite, summarize, ask

    var id: String { rawValue }
    var isFormat: Bool {
        switch self {
        case .explain, .rewrite, .summarize, .ask: false
        default: true
        }
    }
    var titleKey: String { "overlay.\(rawValue)" }
    var shortLabel: String? {
        switch self {
        case .title: "H₁"
        case .heading: "H₂"
        case .subheading: "H₃"
        case .body: "A"
        case .monostyled: "M"
        default: nil
        }
    }
    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .strikethrough: "strikethrough"
        case .highlight: "pencil.tip"
        case .title, .heading, .subheading, .body: "textformat"
        case .monostyled: "curlybraces"
        case .bulletedList: "list.bullet"
        case .dashedList: "list.dash"
        case .numberedList: "list.number"
        case .checklist: "checklist"
        case .quote: "quote.opening"
        case .explain: "lightbulb"
        case .rewrite: "pencil.line"
        case .summarize: "text.alignleft"
        case .ask: "questionmark.bubble"
        }
    }
}

@MainActor
final class SelectionPaletteConfiguration: ObservableObject {
    static let shared = SelectionPaletteConfiguration()
    @Published private(set) var rows: [[SelectionPaletteAction]]

    var available: [SelectionPaletteAction] {
        let selected = Set(rows.flatMap { $0 })
        return SelectionPaletteAction.allCases.filter { !selected.contains($0) }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: "selectionPalette.rows") as? [[String]],
           saved.count == 2 {
            rows = Self.normalized(saved.map { $0.compactMap(SelectionPaletteAction.init(rawValue:)) })
        } else {
            let oldFormats = defaults.stringArray(forKey: "selectionPalette.formats")?
                .compactMap { $0 == "list" ? .bulletedList : SelectionPaletteAction(rawValue: $0) }
                .filter(\.isFormat) ?? [.bold, .italic, .underline, .quote, .bulletedList]
            let oldAI = defaults.stringArray(forKey: "selectionPalette.ai")?
                .compactMap(SelectionPaletteAction.init(rawValue:))
                .filter { !$0.isFormat } ?? [.explain, .rewrite, .summarize, .ask]
            rows = Self.normalized([oldFormats, oldAI])
        }
    }

    func place(_ action: SelectionPaletteAction, in row: Int,
               near target: SelectionPaletteAction? = nil, after: Bool = false) {
        guard (0..<2).contains(row), target != action else { return }
        var updated = rows
        for index in updated.indices { updated[index].removeAll { $0 == action } }
        let destination = target.flatMap { updated[row].firstIndex(of: $0) }
            .map { $0 + (after ? 1 : 0) } ?? updated[row].count
        updated[row].insert(action, at: destination)
        save(updated)
    }

    func remove(_ action: SelectionPaletteAction) {
        var updated = rows
        for index in updated.indices { updated[index].removeAll { $0 == action } }
        save(updated)
    }

    private func save(_ value: [[SelectionPaletteAction]]) {
        rows = Self.normalized(value)
        UserDefaults.standard.set(rows.map { $0.map(\.rawValue) }, forKey: "selectionPalette.rows")
    }

    private static func normalized(_ value: [[SelectionPaletteAction]]) -> [[SelectionPaletteAction]] {
        var seen = Set<SelectionPaletteAction>()
        return value.prefix(2).map { row in
            row.filter { seen.insert($0).inserted }
        }
    }
}
