import Combine
import Foundation

enum SelectionPaletteAction: String, CaseIterable, Identifiable, Codable {
    case bold, italic, underline, quote, list
    case explain, summarize, rewrite, ask

    var id: String { rawValue }
    var isFormat: Bool {
        switch self {
        case .bold, .italic, .underline, .quote, .list: true
        default: false
        }
    }
    var titleKey: String { "overlay.\(rawValue)" }
    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .quote: "quote.opening"
        case .list: "list.bullet"
        case .explain: "lightbulb"
        case .summarize: "text.alignleft"
        case .rewrite: "pencil.line"
        case .ask: "questionmark.bubble"
        }
    }
}

@MainActor
final class SelectionPaletteConfiguration: ObservableObject {
    static let shared = SelectionPaletteConfiguration()
    @Published private(set) var formats: [SelectionPaletteAction]
    @Published private(set) var ai: [SelectionPaletteAction]

    private init() {
        func restored(_ key: String, defaults: [SelectionPaletteAction], format: Bool)
            -> [SelectionPaletteAction] {
            guard let names = UserDefaults.standard.stringArray(forKey: key) else { return defaults }
            var seen = Set<SelectionPaletteAction>()
            return names.compactMap(SelectionPaletteAction.init(rawValue:))
                .filter { $0.isFormat == format && seen.insert($0).inserted }
        }
        formats = restored("selectionPalette.formats", defaults:
            [.bold, .italic, .underline, .quote, .list], format: true)
        ai = restored("selectionPalette.ai", defaults:
            [.explain, .summarize, .rewrite, .ask], format: false)
    }

    func setEnabled(_ action: SelectionPaletteAction, enabled: Bool) {
        var items = action.isFormat ? formats : ai
        items.removeAll { $0 == action }
        if enabled { items.append(action) }
        save(items, format: action.isFormat)
    }

    func move(_ action: SelectionPaletteAction, before target: SelectionPaletteAction) {
        guard action.isFormat == target.isFormat else { return }
        var items = action.isFormat ? formats : ai
        guard items.contains(action), items.contains(target), action != target else { return }
        items.removeAll { $0 == action }
        guard let targetIndex = items.firstIndex(of: target) else { return }
        items.insert(action, at: targetIndex)
        save(items, format: action.isFormat)
    }

    private func save(_ items: [SelectionPaletteAction], format: Bool) {
        if format { formats = items } else { ai = items }
        UserDefaults.standard.set(items.map(\.rawValue),
                                  forKey: format ? "selectionPalette.formats" : "selectionPalette.ai")
    }
}
