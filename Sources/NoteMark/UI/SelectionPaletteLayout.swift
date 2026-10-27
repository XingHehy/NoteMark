import CoreGraphics

enum SelectionPaletteLayout {
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 6
    static let buttonHeight: CGFloat = 28

    static func width(for action: SelectionPaletteAction) -> CGFloat {
        action.isFormat ? 34 : 52
    }

    static func rowWidth(_ row: [SelectionPaletteAction]) -> CGFloat {
        guard !row.isEmpty else { return 0 }
        return row.map(width(for:)).reduce(0, +) + CGFloat(row.count - 1) * spacing
    }

    static func contentWidth(rows: [[SelectionPaletteAction]]) -> CGFloat {
        max(108, rows.map(rowWidth).max() ?? 0)
    }

    static func width(for action: SelectionPaletteAction,
                      in row: [SelectionPaletteAction], rows: [[SelectionPaletteAction]]) -> CGFloat {
        guard !row.isEmpty else { return width(for: action) }
        let extra = max(0, contentWidth(rows: rows) - rowWidth(row))
        return width(for: action) + extra / CGFloat(row.count)
    }

    static func panelSize(rows: [[SelectionPaletteAction]]) -> CGSize {
        let width = contentWidth(rows: rows) + padding * 2
        let height = buttonHeight * 2 + spacing + padding * 2
        return CGSize(width: width, height: height)
    }
}
