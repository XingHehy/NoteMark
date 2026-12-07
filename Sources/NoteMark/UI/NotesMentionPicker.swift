import SwiftUI

struct NotesMentionPicker: View {
    @ObservedObject private var library = NotesLibraryModel.shared
    let query: String
    let language: AppLanguage
    @Binding var highlightedID: String?
    let select: (NotesSearchItem) -> Void

    private var results: [NotesSearchItem] { library.matches(query, limit: 20) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.tr("ai.mention.title", language: language))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if library.isLoading {
                    ProgressView().controlSize(.small)
                }
                Button {
                    library.load(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("quickOpen.refresh", language: language))
                .accessibilityLabel(L10n.tr("quickOpen.refresh", language: language))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if library.isLoading && results.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } else if let error = library.errorMessage, results.isEmpty {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(12)
            } else if results.isEmpty {
                Text(L10n.tr("quickOpen.empty", language: language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(24)
            } else {
                NotesPickerSplitView(
                    results: results,
                    highlightedID: $highlightedID,
                    listHeight: 260,
                    scrollOnHighlightChange: true,
                    select: select
                )
            }
        }
        .frame(width: 550)
        .onAppear { library.load() }
    }
}

struct NotesPickerSplitView: View {
    let results: [NotesSearchItem]
    @Binding var highlightedID: String?
    let listHeight: CGFloat
    let scrollOnHighlightChange: Bool
    let select: (NotesSearchItem) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoverDrivenID: String?

    private var activeItem: NotesSearchItem? {
        results.first { $0.id == highlightedID } ?? results.first
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let selectedID = activeItem?.id
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(results) { item in
                            let isSelected = item.id == selectedID
                            Button {
                                select(item)
                            } label: {
                                NotePickerListRow(item: item, isSelected: isSelected)
                                    .background(
                                        isSelected
                                            ? Color.accentColor.opacity(isDark ? 0.22 : 0.13)
                                            : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 7)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                            .onHover { hovering in
                                if hovering {
                                    hoverDrivenID = item.id
                                    highlightedID = item.id
                                }
                            }
                        }
                    }
                    .padding(7)
                }
                .frame(width: 244, height: listHeight)
                .onChange(of: highlightedID) { _, id in
                    guard scrollOnHighlightChange, let id else { return }
                    if id == hoverDrivenID {
                        hoverDrivenID = nil
                    } else {
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }

            Divider()

            NotePickerPreviewPane(item: activeItem)
                .frame(maxWidth: .infinity)
                .frame(height: listHeight)
                .background(isDark ? Color.white.opacity(0.025) : Color.black.opacity(0.018))
        }
    }
}

private struct NotePickerListRow: View {
    let item: NotesSearchItem
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "note.text")
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.orange.opacity(0.85))
                    }
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let shortDate = item.shortModifiedDate {
                        Text(shortDate)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
                let subtitle = item.previewSnippet.isEmpty ? item.folder : item.previewSnippet
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NotePickerPreviewPane: View {
    let item: NotesSearchItem?

    var body: some View {
        if let item {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if !item.detailMetadataLine.isEmpty {
                        Text(item.detailMetadataLine)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 11)

                Divider()

                ScrollView {
                    let bodySource = item.bodyWithoutDuplicateTitle.isEmpty ? item.text : item.bodyWithoutDuplicateTitle
                    Group {
                        if bodySource.isEmpty {
                            Text("—")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            MarkdownMessageView(source: bodySource, baseFontSize: 12)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Spacer()
        }
    }
}

extension NotesSearchItem {
    var shortModifiedDate: String? {
        modifiedAt?.formatted(.dateTime.month(.abbreviated).day())
    }

    var detailMetadataLine: String {
        var parts: [String] = []
        let trimmedFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFolder.isEmpty {
            parts.append(trimmedFolder)
        }
        if let modifiedAt {
            parts.append(modifiedAt.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }
}
