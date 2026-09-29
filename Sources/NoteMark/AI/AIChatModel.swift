import Combine
import Foundation

struct AIChatEntry: Codable, Identifiable {
    let id: UUID
    let role: String
    var text: String
    let noteTitle: String?
    let noteTitles: [String]?
    let fileNames: [String]?
    let imageNames: [String]?

    init(role: String, text: String, noteTitle: String? = nil,
         noteTitles: [String]? = nil, fileNames: [String]? = nil,
         imageNames: [String]? = nil, id: UUID = UUID()) {
        self.id = id
        self.role = role
        self.text = text
        self.noteTitle = noteTitle
        self.noteTitles = noteTitles
        self.fileNames = fileNames
        self.imageNames = imageNames
    }
}

struct AINoteAttachment: Equatable {
    let title: String
    let content: String

    init?(text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        content = text
        let firstLine = text.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        title = String(firstLine.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
    }

    init(item: NotesSearchItem) {
        title = item.title
        content = item.text
    }
}

struct AIChatSession: Codable, Identifiable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var title: String
    var messages: [AIChatEntry]
    var conversation: [OpenAICompatibleClient.Message]
}

@MainActor
final class AIChatModel: ObservableObject {
    @Published var messages: [AIChatEntry] = []
    @Published var draft = ""
    @Published var attachedNotes: [AINoteAttachment] = []
    @Published var attachedFiles: [AILocalFileAttachment] = []
    @Published var attachedImages: [AIImageAttachment] = []
    @Published var attachedSelection: String?
    @Published var isSending = false
    @Published var errorMessage: String?
    @Published private(set) var historyErrorMessage: String?
    @Published private(set) var history: [AIChatSession] = []
    @Published private(set) var activeSessionID: UUID?
    @Published var keepsWindowOnTop = UserDefaults.standard.bool(forKey: "ai.chat.keepOnTop") {
        didSet { UserDefaults.standard.set(keepsWindowOnTop, forKey: "ai.chat.keepOnTop") }
    }
    private var conversation: [OpenAICompatibleClient.Message] = []
    private var defaultNote: AINoteAttachment?
    private let historyRepository = AIChatHistoryRepository.shared
    private var historyObserver: AnyCancellable?

    var canAttachCurrentNote: Bool {
        defaultNote.map { !attachedNotes.contains($0) } ?? false
    }

    init() {
        history = historyRepository.sessions
        if !historyRepository.isAvailable {
            historyErrorMessage = L10n.tr(
                "ai.chat.historyLoadError", language: AppModel.shared.language
            )
        }
        historyObserver = historyRepository.$sessions.sink { [weak self] sessions in
            self?.history = sessions
        }
    }

    func prepare(note: AINoteAttachment?, selection: String?, instruction: String? = nil) {
        guard !isSending else { return }
        if defaultNote != note {
            newConversation()
        }
        defaultNote = note
        if messages.isEmpty { attachedNotes = note.map { [$0] } ?? [] }
        attachedSelection = selection
        errorMessage = nil
        if let instruction {
            draft = instruction
        }
    }

    func attachCurrentNote() {
        if let defaultNote, !attachedNotes.contains(defaultNote) {
            attachedNotes.append(defaultNote)
        }
    }

    func attach(_ item: NotesSearchItem) {
        let note = AINoteAttachment(item: item)
        if !attachedNotes.contains(note) { attachedNotes.append(note) }
    }

    func newConversation() {
        guard !isSending else { return }
        messages = []
        conversation = []
        activeSessionID = nil
        draft = ""
        attachedSelection = nil
        attachedNotes = defaultNote.map { [$0] } ?? []
        attachedFiles = []
        attachedImages = []
        errorMessage = nil
    }

    func openHistory(_ id: UUID) {
        guard !isSending, let session = history.first(where: { $0.id == id }) else { return }
        activeSessionID = id
        messages = session.messages
        conversation = session.conversation
        draft = ""
        attachedNotes = []
        attachedFiles = []
        attachedImages = []
        attachedSelection = nil
        errorMessage = nil
    }

    func deleteHistory(_ id: UUID) {
        guard !isSending else { return }
        let wasActive = activeSessionID == id
        do {
            try historyRepository.delete(id)
            historyErrorMessage = nil
            if wasActive { newConversation() }
        } catch {
            historyErrorMessage = L10n.tr(
                "ai.chat.historySaveError", language: AppModel.shared.language
            )
            errorMessage = historyErrorMessage
        }
    }

    func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!text.isEmpty || !attachedFiles.isEmpty || !attachedImages.isEmpty),
              !isSending else { return }
        do {
            try AIProviderStore.shared.ensureSecretsAvailable(language: AppModel.shared.language)
        } catch {
            errorMessage = AIErrorMessage.text(error, language: AppModel.shared.language)
            return
        }
        guard let choice = AIProviderStore.shared.selectedChoice else {
            errorMessage = "No AI model is configured"
            return
        }
        let notes = attachedNotes
        let files = attachedFiles
        let images = attachedImages
        let selection = attachedSelection
        var prompt = "Request:\n\(text.isEmpty ? "Describe the attached content." : text)"
        for (index, note) in notes.enumerated() {
            prompt += "\n\nReferenced Apple Note \(index + 1) (\(note.title)):\n\(note.content)"
        }
        for (index, file) in files.enumerated() {
            prompt += "\n\nAttached file \(index + 1) (\(file.name)):\n\(file.text)"
        }
        if let selection {
            prompt += "\n\nSelected text to focus on:\n\(selection)"
        }
        let userMessage = OpenAICompatibleClient.Message(
            role: "user", content: prompt, imageURLs: images.map(\.dataURL)
        )
        draft = ""
        attachedNotes = []
        attachedFiles = []
        attachedImages = []
        attachedSelection = nil
        messages.append(AIChatEntry(
            role: "user", text: text.isEmpty
                ? L10n.tr("ai.chat.attachmentMessage", language: AppModel.shared.language)
                : text, noteTitle: notes.first?.title,
            noteTitles: notes.map(\.title), fileNames: files.map(\.name),
            imageNames: images.map(\.name)
        ))
        let assistantID = UUID()
        messages.append(AIChatEntry(role: "assistant", text: "", id: assistantID))
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            let key = AIProviderStore.shared.apiKey(for: choice.provider.id)
            let reply = try await OpenAICompatibleClient().completeStreaming(
                messages: conversation + [userMessage], choice: choice, apiKey: key,
                global: AIProviderStore.shared.globalNetwork
            ) { [weak self] partial in
                guard let self,
                      let index = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }
                self.messages[index].text = partial
            }
            conversation.append(userMessage)
            conversation.append(.init(role: "assistant", content: reply))
            if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                messages[index].text = reply
            }
            saveConversation()
        } catch {
            errorMessage = AIErrorMessage.text(error, language: AppModel.shared.language)
            draft = text
            attachedNotes = notes
            attachedFiles = files
            attachedImages = images
            attachedSelection = selection
            messages.removeAll { $0.id == assistantID }
            if messages.last?.role == "user" { messages.removeLast() }
        }
    }

    private func saveConversation() {
        guard let firstUser = messages.first(where: { $0.role == "user" }) else { return }
        let now = Date()
        let id = activeSessionID ?? UUID()
        let created = history.first(where: { $0.id == id })?.createdAt ?? now
        let title = String(firstUser.text.components(separatedBy: .newlines)
            .first?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48) ?? "")
        let session = AIChatSession(
            id: id, createdAt: created, updatedAt: now, title: title,
            messages: messages, conversation: conversation
        )
        activeSessionID = id
        do {
            try historyRepository.upsert(session)
            historyErrorMessage = nil
        } catch {
            historyErrorMessage = L10n.tr(
                "ai.chat.historySaveError", language: AppModel.shared.language
            )
            errorMessage = historyErrorMessage
        }
    }
}
