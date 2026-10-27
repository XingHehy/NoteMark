import SwiftUI
import UniformTypeIdentifiers

private struct PaletteDropPosition: Equatable {
    let row: Int
    let index: Int
}

private struct PaletteRowDropDelegate: DropDelegate {
    let update: (CGFloat) -> Void
    let complete: () -> Bool
    let exit: () -> Void

    func dropEntered(info: DropInfo) { update(info.location.x) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info.location.x)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { exit() }

    func performDrop(info: DropInfo) -> Bool { complete() }
}

private struct PaletteFlowLayout: Layout {
    let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let availableWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > availableWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > bounds.width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y),
                          proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct SelectionPaletteSettingsView: View {
    @ObservedObject private var configuration = SelectionPaletteConfiguration.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredAction: SelectionPaletteAction?
    @State private var draggingAction: SelectionPaletteAction?
    @State private var dropPosition: PaletteDropPosition?
    let language: AppLanguage
    private let insertionReserve: CGFloat = 16

    private var displayedRows: [[SelectionPaletteAction]] {
        guard dropPosition != nil, let draggingAction else { return configuration.rows }
        return configuration.rows.map { $0.filter { $0 != draggingAction } }
    }

    private var previewWidth: CGFloat {
        let size = SelectionPaletteLayout.panelSize(rows: displayedRows)
        let widestCount = displayedRows.map(\.count).max() ?? 0
        return max(134, size.width + CGFloat(widestCount) * 4 + insertionReserve)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("selection.title"))
                        .font(.system(size: 25, weight: .bold))
                    Text(tr("selection.help"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: SelectionPaletteLayout.spacing) {
                    ForEach(0..<2, id: \.self) { index in
                        previewRow(index)
                    }
                }
                .padding(SelectionPaletteLayout.padding)
                .frame(width: previewWidth)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(0.1)))
                .animation(.spring(response: 0.25, dampingFraction: 0.8),
                           value: configuration.rows)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("selection.available"))
                        .font(.system(size: 14, weight: .semibold))
                    PaletteFlowLayout() {
                        ForEach(configuration.available) { item in
                            availableCard(item)
                            .onDrag {
                                draggingAction = item
                                return NSItemProvider(object: item.rawValue as NSString)
                            } preview: {
                                availableCard(item)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(28)
        }
    }

    private func previewRow(_ index: Int) -> some View {
        let items = displayedRows[index]
        let rowWidth = previewWidth - SelectionPaletteLayout.padding * 2
        return HStack(spacing: SelectionPaletteLayout.spacing) {
            ForEach(0...items.count, id: \.self) { slot in
                if dropPosition == PaletteDropPosition(row: index, index: slot) {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 3, height: 25)
                        .padding(.horizontal, 4)
                        .transition(.scale(scale: 0.45).combined(with: .opacity))
                }
                if slot < items.count {
                    previewButton(items[slot], width: previewButtonWidth(
                        for: items[slot], in: items
                    ))
                }
            }
            if items.isEmpty {
                Text(tr("selection.dropHere"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        .frame(minWidth: rowWidth, minHeight: SelectionPaletteLayout.buttonHeight + 4)
        .contentShape(Rectangle())
        .onDrop(of: [UTType.utf8PlainText.identifier], delegate: PaletteRowDropDelegate(
            update: { x in updateDropPosition(in: index, at: x) },
            complete: { completeDrop(in: index) },
            exit: {
                if dropPosition?.row == index { dropPosition = nil }
            }
        ))
    }

    private func previewButton(_ item: SelectionPaletteAction, width: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            compactButton(item, width: width)
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .onDrag {
                    hoveredAction = nil
                    draggingAction = item
                    return NSItemProvider(object: item.rawValue as NSString)
                } preview: {
                    dragPreview(item)
                }
            Button {
                withAnimation {
                    hoveredAction = nil
                    configuration.remove(item)
                }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 13))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.secondary, Color(nsColor: .windowBackgroundColor))
            }
            .buttonStyle(.plain)
            .help(tr("selection.remove"))
            .offset(x: 4, y: -4)
            .opacity(hoveredAction == item ? 1 : 0)
            .allowsHitTesting(hoveredAction == item)
        }
        .padding(.top, 4)
        .padding(.trailing, 4)
        .scaleEffect(hoveredAction == item && !reduceMotion ? 1.08 : 1)
        .zIndex(hoveredAction == item ? 1 : 0)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.58)) {
                if hovering {
                    hoveredAction = item
                } else if hoveredAction == item {
                    hoveredAction = nil
                }
            }
        }
    }

    private func compactButton(_ item: SelectionPaletteAction, width: CGFloat) -> some View {
        actionIcon(item)
            .font(.system(size: 13, weight: .medium))
            .frame(width: width,
                   height: SelectionPaletteLayout.buttonHeight)
            .background(Color.primary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 7))
    }

    private func dragPreview(_ item: SelectionPaletteAction) -> some View {
        let row = configuration.rows.first(where: { $0.contains(item) }) ?? [item]
        return compactButton(item, width: previewButtonWidth(for: item, in: row))
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
    }

    private func previewButtonWidth(for item: SelectionPaletteAction,
                                    in row: [SelectionPaletteAction]) -> CGFloat {
        guard !row.isEmpty else { return SelectionPaletteLayout.width(for: item) }
        let targetWidth = previewWidth - SelectionPaletteLayout.padding * 2 - insertionReserve
        let baseWidth = SelectionPaletteLayout.rowWidth(row) + CGFloat(row.count) * 4
        return SelectionPaletteLayout.width(for: item)
            + max(0, targetWidth - baseWidth) / CGFloat(row.count)
    }

    private func availableCard(_ item: SelectionPaletteAction) -> some View {
        HStack(spacing: 8) {
            if item.isFormat {
                actionIcon(item).frame(width: 21)
            } else {
                Image(systemName: item.symbol).frame(width: 21)
            }
            Text(tr(item.titleKey)).fixedSize(horizontal: true, vertical: false)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(Color.primary.opacity(0.07)))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }

    private func updateDropPosition(in row: Int, at x: CGFloat) {
        guard draggingAction != nil else { return }
        let items = configuration.rows[row].filter { $0 != draggingAction }
        var cursor: CGFloat = 0
        var slot = items.count
        for (index, item) in items.enumerated() {
            let width = previewButtonWidth(for: item, in: items) + 4
            if x < cursor + width / 2 {
                slot = index
                break
            }
            cursor += width + SelectionPaletteLayout.spacing
        }
        let next = PaletteDropPosition(row: row, index: slot)
        guard dropPosition != next else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.76)) {
            dropPosition = next
        }
    }

    private func completeDrop(in row: Int) -> Bool {
        guard let draggingAction else { return false }
        let items = configuration.rows[row].filter { $0 != draggingAction }
        let slot = min(dropPosition?.row == row ? dropPosition!.index : items.count, items.count)
        let target = slot < items.count ? items[slot] : nil
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.74)) {
            configuration.place(draggingAction, in: row, near: target)
            dropPosition = nil
            self.draggingAction = nil
        }
        return true
    }

    @ViewBuilder
    private func actionIcon(_ item: SelectionPaletteAction) -> some View {
        if item.isFormat {
            if let short = item.shortLabel {
                Text(short).font(.system(size: 13, weight: .semibold))
            } else {
                Image(systemName: item.symbol)
            }
        } else {
            Text(tr(item.titleKey))
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}
