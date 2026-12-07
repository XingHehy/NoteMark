import SwiftUI

struct NoteAttachmentPicker: View {
    @ObservedObject private var library = NotesLibraryModel.shared
    let language: AppLanguage
    let select: (NotesSearchItem) -> Void
    @State private var query = ""
    @State private var highlightedID: String?

    private var results: [NotesSearchItem] { library.matches(query, limit: 30) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField(L10n.tr("ai.chat.searchNotes", language: language), text: $query)
                    .textFieldStyle(.roundedBorder)
                if library.isLoading {
                    ProgressView().controlSize(.small)
                }
                Button {
                    library.load(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("quickOpen.refresh", language: language))
                .accessibilityLabel(L10n.tr("quickOpen.refresh", language: language))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if library.isLoading && results.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } else if let error = library.errorMessage, results.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(16)
            } else if results.isEmpty {
                Text(L10n.tr("quickOpen.empty", language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(24)
            } else {
                NotesPickerSplitView(
                    results: results,
                    highlightedID: $highlightedID,
                    listHeight: 270,
                    scrollOnHighlightChange: false,
                    select: select
                )
            }
        }
        .frame(width: 550)
        .onChange(of: query) { _, _ in highlightedID = nil }
        .onAppear { library.load() }
    }
}
