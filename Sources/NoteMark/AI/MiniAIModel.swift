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
    private let currentNote: AINoteAttachment?
    private var observers: Set<AnyCancellable> = []

    init(currentNote: AINoteAttachment?) {
        chat = AIChatModel()
        self.currentNote = currentNote
        attachedNotes = currentNote.map { [$0] } ?? []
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
