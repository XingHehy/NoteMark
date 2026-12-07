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
    let noteReferences: [AIChatNoteReference]?
    let fileReferences: [AIChatFileReference]?
    let imageReferences: [AIChatImageReference]?
    let selectionPreview: String?
    let createdAt: Date?
    let attachmentOnly: Bool?

    init(role: String, text: String, noteTitle: String? = nil,
         noteTitles: [String]? = nil, fileNames: [String]? = nil,
         imageNames: [String]? = nil,
         noteReferences: [AIChatNoteReference]? = nil,
         fileReferences: [AIChatFileReference]? = nil,
         imageReferences: [AIChatImageReference]? = nil,
         selectionPreview: String? = nil,
         createdAt: Date? = Date(), attachmentOnly: Bool? = nil,
         id: UUID = UUID()) {
        self.id = id
        self.role = role
        self.text = text
        self.noteTitle = noteTitle
        self.noteTitles = noteTitles
        self.fileNames = fileNames
        self.imageNames = imageNames
        self.noteReferences = noteReferences
        self.fileReferences = fileReferences
        self.imageReferences = imageReferences
        self.selectionPreview = selectionPreview
        self.createdAt = createdAt
        self.attachmentOnly = attachmentOnly
    }
}

struct AIChatNoteReference: Codable {
    let noteID: String?
    let title: String
    let preview: String
}

struct AIChatFileReference: Codable {
    let name: String
    let path: String
    let preview: String
    let archivedPath: String?
}

struct AIChatImageReference: Codable {
    let name: String
    let path: String
    let thumbnailDataURL: String
    let conversationIndex: Int
    let imageIndex: Int
    let archivedPath: String?
}

struct AINoteAttachment: Equatable {
    let noteID: String?
    let title: String
    let content: String

    init?(text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        content = text
        noteID = nil
        let firstLine = text.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        title = String(firstLine.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
    }

    init(item: NotesSearchItem) {
        noteID = item.id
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
    private var preparedRawNoteContent: String?
    private var noteEnrichmentTask: Task<Void, Never>?
    @Published private(set) var preferredChoiceID: String?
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
        let noteChanged = note?.noteID != nil
            ? (defaultNote != note)
            : (preparedRawNoteContent != note?.content)
        if noteChanged {
            noteEnrichmentTask?.cancel()
            noteEnrichmentTask = nil
            newConversation()
            preparedRawNoteContent = note?.content
            defaultNote = note
            if messages.isEmpty { attachedNotes = note.map { [$0] } ?? [] }
        } else {
            if defaultNote == nil, let note {
                defaultNote = note
            }
            if messages.isEmpty, attachedNotes.isEmpty, let activeDefault = defaultNote ?? note {
                attachedNotes = [activeDefault]
            }
        }
        attachedSelection = selection
        errorMessage = nil
        if let instruction {
            draft = instruction
        }
        if let note, note.noteID == nil, defaultNote?.noteID == nil, !note.title.isEmpty {
            noteEnrichmentTask?.cancel()
            noteEnrichmentTask = Task { [weak self] in
                guard let item = try? await NotesSearchService.loadNote(
                    matchingTitle: note.title,
                    plainText: note.content
                ), !Task.isCancelled, let self else { return }
                let enriched = AINoteAttachment(item: item)
                if self.defaultNote == note {
                    self.defaultNote = enriched
                }
                if let idx = self.attachedNotes.firstIndex(of: note) {
                    self.attachedNotes[idx] = enriched
                }
            }
        }
    }

    func preferModel(_ choiceID: String?) {
        preferredChoiceID = choiceID
    }

    func selectModel(_ choiceID: String) {
        guard AIProviderStore.shared.choice(id: choiceID) != nil else { return }
        preferredChoiceID = choiceID
    }

    var currentChoice: AIModelChoice? {
        preferredChoiceID.flatMap { AIProviderStore.shared.choice(id: $0) }
            ?? AIProviderStore.shared.defaultChoice
    }

    var currentNoteTitle: String? {
        let title = defaultNote?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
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
        preferredChoiceID = nil
    }

    func openHistory(_ id: UUID) {
        guard !isSending, let session = history.first(where: { $0.id == id }) else { return }
        noteEnrichmentTask?.cancel()
        noteEnrichmentTask = nil
        activeSessionID = id
        messages = session.messages
        conversation = session.conversation
        draft = ""
        attachedNotes = []
        attachedFiles = []
        attachedImages = []
        attachedSelection = nil
        errorMessage = nil
        preferredChoiceID = nil
    }

    func deleteHistory(_ id: UUID) {
        guard !isSending else { return }
        let wasActive = activeSessionID == id
        do {
            let entryIDs = history.first(where: { $0.id == id })?.messages.map(\.id) ?? []
            try historyRepository.delete(id)
            for entryID in entryIDs { AIChatAttachmentStore.remove(entryID: entryID) }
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
        guard let choice = currentChoice else {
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
        let userConversationIndex = conversation.count
        let entryID = UUID()
        let archivedFiles: [String]
        let archivedImages: [String]
        do {
            archivedFiles = try files.enumerated().map { index, file in
                try AIChatAttachmentStore.archive(file.url, entryID: entryID,
                                                  index: index, kind: "file")
            }
            archivedImages = try images.enumerated().map { index, image in
                try AIChatAttachmentStore.archiveImage(image.dataURL, entryID: entryID,
                                                       index: index)
            }
        } catch {
            AIChatAttachmentStore.remove(entryID: entryID)
            errorMessage = error.localizedDescription
            return
        }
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
            imageNames: images.map(\.name),
            noteReferences: notes.map {
                AIChatNoteReference(noteID: $0.noteID, title: $0.title,
                                    preview: String($0.content.prefix(240)))
            },
            fileReferences: files.enumerated().map { index, file in
                AIChatFileReference(name: file.name, path: file.url.path,
                                    preview: String(file.text.prefix(240)),
                                    archivedPath: archivedFiles[index])
            },
            imageReferences: images.enumerated().map { index, image in
                AIChatImageReference(name: image.name, path: image.url?.path ?? "",
                                     thumbnailDataURL: image.thumbnailDataURL,
                                     conversationIndex: userConversationIndex,
                                     imageIndex: index,
                                     archivedPath: archivedImages[index])
            },
            selectionPreview: selection.flatMap {
                let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : String(trimmed.prefix(240))
            },
            attachmentOnly: text.isEmpty,
            id: entryID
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
            AIChatAttachmentStore.remove(entryID: entryID)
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

    func imageDataURL(for reference: AIChatImageReference) -> String? {
        guard conversation.indices.contains(reference.conversationIndex),
              conversation[reference.conversationIndex].imageURLs.indices.contains(reference.imageIndex)
        else { return nil }
        return conversation[reference.conversationIndex].imageURLs[reference.imageIndex]
    }

    func legacyImageDataURLs(for entryID: UUID) -> [String] {
        guard let messageIndex = messages.firstIndex(where: { $0.id == entryID }) else {
            return []
        }
        let ordinal = messages[..<messageIndex].filter { $0.role == "user" }.count
        let userMessages = conversation.filter { $0.role == "user" }
        guard userMessages.indices.contains(ordinal) else { return [] }
        return userMessages[ordinal].imageURLs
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
