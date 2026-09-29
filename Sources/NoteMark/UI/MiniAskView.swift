import AppKit
import SwiftUI

struct MiniAskView: View {
    @ObservedObject var model: MiniAIModel
    @ObservedObject private var library = NotesLibraryModel.shared
    @ObservedObject private var providers = AIProviderStore.shared
    let language: AppLanguage
    let settings: () -> Void
    let close: () -> Void

    @FocusState private var inputFocused: Bool
    @State private var showMentions = false
    @State private var highlightedMentionID: String?
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.secondary)
                TextField(tr("miniAsk.placeholder"), text: $model.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($inputFocused)
                    .onSubmit {
                        if showMentions {
                            if let item = selectedMention { attachMention(item) }
                        } else {
                            Task { await model.send() }
                        }
                    }
                    .popover(isPresented: $showMentions, arrowEdge: .bottom) {
                        NotesMentionPicker(
                            query: NotesMention.query(in: model.draft) ?? "",
                            language: language,
                            highlightedID: $highlightedMentionID
                        ) { item in
                            attachMention(item)
                        }
                    }
                Button(action: settings) {
                    Image(systemName: "gearshape").frame(width: 27, height: 27)
                }
                .help(tr("ai.chat.configure"))
                .accessibilityLabel(tr("ai.chat.configure"))
                if model.isSending { ProgressView().controlSize(.small) }
                Button {
                    Task { await model.send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 27, height: 27)
                        .foregroundStyle(.white)
                        .background(Color.accentColor, in: Circle())
                }
                .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || model.isSending || providers.selectedChoice == nil)
                .help(tr("ai.chat.send"))
                .accessibilityLabel(tr("ai.chat.send"))
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 27, height: 27)
                }
                .help(tr("ai.selection.close"))
                .accessibilityLabel(tr("ai.selection.close"))
            }
            .buttonStyle(.plain)

            if !model.attachedNotes.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(model.attachedNotes.indices, id: \.self) { index in
                            HStack(spacing: 5) {
                                Image(systemName: "note.text")
                                Text(model.attachedNotes[index].title).lineLimit(1)
                                Button {
                                    model.attachedNotes.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.plain)
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(13)
        .frame(width: 500)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17)
            .strokeBorder(Color.primary.opacity(0.10)))
        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
        .onAppear {
            inputFocused = true
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard inputFocused, showMentions else { return event }
                switch event.keyCode {
                case 125: moveMention(1); return nil
                case 126: moveMention(-1); return nil
                case 36, 76:
                    if let item = selectedMention { attachMention(item) }
                    return nil
                default: return event
                }
            }
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onChange(of: model.draft) { _, draft in
            showMentions = NotesMention.query(in: draft) != nil
            highlightedMentionID = nil
            if showMentions { library.load() }
        }
        .onExitCommand(perform: close)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }

    private var mentionResults: [NotesSearchItem] {
        library.matches(NotesMention.query(in: model.draft) ?? "", limit: 20)
    }

    private var selectedMention: NotesSearchItem? {
        mentionResults.first(where: { $0.id == highlightedMentionID }) ?? mentionResults.first
    }

    private func moveMention(_ offset: Int) {
        let items = mentionResults
        guard !items.isEmpty else { return }
        let current = items.firstIndex(where: { $0.id == highlightedMentionID }) ?? 0
        highlightedMentionID = items[min(max(current + offset, 0), items.count - 1)].id
    }

    private func attachMention(_ item: NotesSearchItem) {
        model.attach(item)
        model.draft = NotesMention.removingQuery(from: model.draft)
        showMentions = false
        inputFocused = true
    }
}
