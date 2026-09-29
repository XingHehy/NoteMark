import SwiftUI

struct SelectionPaletteSettingsView: View {
    @ObservedObject private var configuration = SelectionPaletteConfiguration.shared
    let language: AppLanguage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("selection.title"))
                        .font(.system(size: 25, weight: .bold))
                    Text(tr("selection.help"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                let previewSize = SelectionPaletteLayout.panelSize(
                    formatCount: configuration.formats.count,
                    aiCount: configuration.ai.count
                )
                VStack(spacing: SelectionPaletteLayout.spacing) {
                    if !configuration.formats.isEmpty { preview(configuration.formats) }
                    if !configuration.ai.isEmpty { preview(configuration.ai) }
                    if configuration.formats.isEmpty && configuration.ai.isEmpty {
                        Text(tr("selection.empty"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(SelectionPaletteLayout.padding)
                .frame(width: max(previewSize.width, 150))
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(0.08)))
                .frame(maxWidth: .infinity)

                editor(format: true)
                editor(format: false)
            }
            .padding(28)
        }
    }

    private func preview(_ items: [SelectionPaletteAction]) -> some View {
        HStack(spacing: SelectionPaletteLayout.spacing) {
            ForEach(items) { item in
                Group {
                    if item.isFormat {
                        Image(systemName: item.symbol)
                    } else {
                        Text(tr(item.titleKey))
                    }
                }
                    .font(.system(size: item.isFormat ? 13 : 11, weight: .medium))
                    .frame(maxWidth: .infinity,
                           minHeight: SelectionPaletteLayout.buttonHeight)
                    .background(Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private func editor(format: Bool) -> some View {
        let items = format ? configuration.formats : configuration.ai
        let available = SelectionPaletteAction.allCases.filter {
            $0.isFormat == format && !items.contains($0)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr(format ? "selection.formatRow" : "selection.aiRow"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(available) { item in
                        Button(tr(item.titleKey)) {
                            configuration.setEnabled(item, enabled: true)
                        }
                    }
                } label: {
                    Label(tr("selection.add"), systemImage: "plus")
                }
                .disabled(available.isEmpty)
            }
            ForEach(items) { item in
                HStack(spacing: 12) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                    Image(systemName: item.symbol)
                        .frame(width: 22)
                    Text(tr(item.titleKey))
                    Spacer()
                    Button {
                        configuration.setEnabled(item, enabled: false)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .help(tr("selection.remove"))
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 9))
                .draggable(item.rawValue)
                .dropDestination(for: String.self) { names, _ in
                    guard let first = names.first,
                          let source = SelectionPaletteAction(rawValue: first) else { return false }
                    configuration.move(source, before: item)
                    return true
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}
