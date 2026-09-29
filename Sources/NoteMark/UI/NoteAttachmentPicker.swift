import SwiftUI

struct NoteAttachmentPicker: View {
    @ObservedObject private var library = NotesLibraryModel.shared
    let language: AppLanguage
    let select: (NotesSearchItem) -> Void
    @State private var query = ""

    private var results: [NotesSearchItem] { library.matches(query, limit: 30) }

    var body: some View {
        VStack(spacing: 8) {
            TextField(L10n.tr("ai.chat.searchNotes", language: language), text: $query)
                .textFieldStyle(.roundedBorder)
            if library.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if let error = library.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red).padding()
            } else if results.isEmpty {
                Text(L10n.tr("quickOpen.empty", language: language))
                    .font(.caption).foregroundStyle(.secondary).padding()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { item in
                            Button { select(item) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "note.text")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title).lineLimit(1)
                                        Text(item.folder).font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(12)
        .frame(width: 310)
        .onAppear { library.load() }
    }
}
