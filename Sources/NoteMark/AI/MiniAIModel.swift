import Combine
import Foundation

@MainActor
final class MiniAIModel: ObservableObject {
    @Published var draft = ""
    @Published var response = ""
    @Published var errorMessage: String?
    @Published var isSending = false
    @Published var hasSubmitted = false
    @Published var attachedNotes: [AINoteAttachment]

    let chat: AIChatModel
    private var currentNote: AINoteAttachment?
    private var enrichmentTask: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []

    init(currentNote: AINoteAttachment?) {
        chat = AIChatModel()
        self.currentNote = currentNote
        attachedNotes = currentNote.map { [$0] } ?? []
        if let note = currentNote, note.noteID == nil, !note.title.isEmpty {
            enrichmentTask = Task { [weak self] in
                guard let item = try? await NotesSearchService.loadNote(
                    matchingTitle: note.title,
                    plainText: note.content
                ), !Task.isCancelled, let self else { return }
                let enriched = AINoteAttachment(item: item)
                if self.currentNote == note {
                    self.currentNote = enriched
                }
                if let idx = self.attachedNotes.firstIndex(of: note) {
                    self.attachedNotes[idx] = enriched
                }
            }
        }
        chat.$messages.sink { [weak self] entries in
            guard let self, self.hasSubmitted else { return }
            self.response = entries.last(where: { $0.role == "assistant" })?.text ?? ""
        }.store(in: &observers)
        chat.$errorMessage.sink { [weak self] error in
            guard let self, self.hasSubmitted else { return }
            self.errorMessage = error
        }.store(in: &observers)
    }

    func attach(_ item: NotesSearchItem) {
        let note = AINoteAttachment(item: item)
        if !attachedNotes.contains(note) { attachedNotes.append(note) }
    }

    func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        guard !chat.isSending else {
            errorMessage = L10n.tr("ai.selection.busy", language: AppModel.shared.language)
            return
        }
        if NotesSearchService.useNotesDatabase {
            await enrichmentTask?.value
        }
        let notes = attachedNotes
        chat.newConversation()
        chat.prepare(note: currentNote, selection: nil, instruction: text)
        chat.attachedNotes = notes
        draft = ""
        attachedNotes = []
        response = ""
        errorMessage = nil
        hasSubmitted = true
        isSending = true
        defer { isSending = false }
        await chat.send()
        if let error = chat.errorMessage {
            errorMessage = error
            draft = text
            attachedNotes = notes
        }
    }
}
