import CoreGraphics

enum SelectionPaletteLayout {
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 6
    static let buttonHeight: CGFloat = 26

    static func panelSize(formatCount: Int, aiCount: Int) -> CGSize {
        func rowWidth(_ count: Int, buttonWidth: CGFloat) -> CGFloat {
            guard count > 0 else { return 0 }
            return CGFloat(count) * buttonWidth + CGFloat(count - 1) * spacing
        }
        let width = max(100, max(rowWidth(formatCount, buttonWidth: 48),
                                 rowWidth(aiCount, buttonWidth: 64)) + padding * 2)
        let rows = (formatCount > 0 ? 1 : 0) + (aiCount > 0 ? 1 : 0)
        let height = CGFloat(rows) * buttonHeight +
            CGFloat(max(0, rows - 1)) * spacing + padding * 2 + 8
        return CGSize(width: width, height: height)
    }
}
