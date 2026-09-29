import SwiftUI

struct NotesMentionPicker: View {
    @ObservedObject private var library = NotesLibraryModel.shared
    let query: String
    let language: AppLanguage
    @Binding var highlightedID: String?
    let select: (NotesSearchItem) -> Void

    private var results: [NotesSearchItem] { library.matches(query, limit: 20) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr("ai.mention.title", language: language))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            if library.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if let error = library.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(8)
            } else if results.isEmpty {
                Text(L10n.tr("quickOpen.empty", language: language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(8)
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(results) { item in
                            Button {
                                select(item)
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "note.text")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        Text(item.folder)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(item.id == (highlightedID ?? results.first?.id)
                                            ? Color.accentColor.opacity(0.12) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                }
                .frame(maxHeight: 230)
                .onChange(of: highlightedID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
                }
            }
        }
        .padding(9)
        .frame(width: 300)
        .onAppear { library.load() }
    }
}
