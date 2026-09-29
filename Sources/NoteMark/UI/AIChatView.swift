import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AIChatView: View {
    @ObservedObject var chat: AIChatModel
    @ObservedObject var providers = AIProviderStore.shared
    @ObservedObject private var library = NotesLibraryModel.shared
    let language: AppLanguage
    let openSettings: () -> Void
    let togglePin: () -> Void

    @State private var showModelPicker = false
    @State private var showMentions = false
    @State private var showNoteAttachmentPicker = false
    @State private var highlightedMentionID: String?
    @State private var keyMonitor: Any?
    @FocusState private var draftFocused: Bool
    @State private var showHistory = false
    @State private var showDeleteConfirmation = false
    @State private var deletionCandidate: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header
            if chat.messages.isEmpty { welcome } else { conversation }
            composer
                .padding(.horizontal, 26)
                .padding(.bottom, 25)
        }
        .frame(minWidth: 600, minHeight: 530)
        .background {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                Rectangle().fill(.regularMaterial)
                Color.white.opacity(0.23)
            }
            .ignoresSafeArea()
        }
        .alert(tr("ai.chat.deleteHistoryConfirm"), isPresented: $showDeleteConfirmation) {
            Button(tr("ai.chat.delete"), role: .destructive) {
                if let deletionCandidate { chat.deleteHistory(deletionCandidate) }
                deletionCandidate = nil
            }
            Button(tr("ai.chat.cancel"), role: .cancel) {
                deletionCandidate = nil
            }
        }
        .onChange(of: chat.draft) { _, draft in
            showMentions = NotesMention.query(in: draft) != nil
            highlightedMentionID = nil
            if showMentions { library.load() }
        }
        .onAppear {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard draftFocused else { return event }
                if showMentions {
                    switch event.keyCode {
                    case 125: moveMention(1); return nil
                    case 126: moveMention(-1); return nil
                    case 36, 76:
                        if let item = selectedMention { attachMention(item) }
                        return nil
                    default: break
                    }
                }
                if (event.keyCode == 36 || event.keyCode == 76),
                   !event.modifierFlags.contains(.shift),
                   !event.modifierFlags.contains(.command), canSend {
                    Task { await chat.send() }
                    return nil
                }
                return event
            }
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
    }

    private var header: some View {
        HStack {
            Label("NoteMark AI", systemImage: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button {
                showHistory.toggle()
            } label: {
                Image(systemName: "clock.arrow.circlepath").frame(width: 34, height: 34)
            }
            .help(tr("ai.chat.history"))
            .accessibilityLabel(tr("ai.chat.history"))
            .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                historyPopover
            }
            Button {
                chat.newConversation()
            } label: {
                Image(systemName: "plus").frame(width: 34, height: 34)
            }
            .help(tr("ai.chat.newConversation"))
            .accessibilityLabel(tr("ai.chat.newConversation"))
            .disabled(chat.isSending)
            Button(action: togglePin) {
                Image(systemName: chat.keepsWindowOnTop ? "pin.fill" : "pin")
                    .frame(width: 34, height: 34)
                    .foregroundStyle(chat.keepsWindowOnTop
                                     ? Color.accentColor : Color.secondary)
            }
            .help(tr(chat.keepsWindowOnTop
                     ? "ai.chat.unpin" : "ai.chat.pin"))
            .accessibilityLabel(tr(chat.keepsWindowOnTop
                                   ? "ai.chat.unpin" : "ai.chat.pin"))
            Button(action: openSettings) {
                Image(systemName: "gearshape").frame(width: 34, height: 34)
            }
            .help(tr("ai.chat.configure"))
            .accessibilityLabel(tr("ai.chat.configure"))
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var historyPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("ai.chat.history"))
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 5)
            if let error = chat.historyErrorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 5)
            } else if chat.history.isEmpty {
                Text(tr("ai.chat.noHistory"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(chat.history) { session in
                            HStack(spacing: 7) {
                                Button {
                                    chat.openHistory(session.id)
                                    showHistory = false
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(session.title)
                                                .font(.system(size: 12, weight: .medium))
                                                .lineLimit(1)
                                            Text(session.updatedAt.formatted(
                                                date: .abbreviated, time: .shortened
                                            ))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if session.id == chat.activeSessionID {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(chat.isSending)
                                Button {
                                    deletionCandidate = session.id
                                    showDeleteConfirmation = true
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(width: 25, height: 25)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .disabled(chat.isSending)
                                .help(tr("ai.chat.delete"))
                                .accessibilityLabel(tr("ai.chat.delete"))
                            }
                            .padding(9)
                            .background(session.id == chat.activeSessionID
                                        ? Color.accentColor.opacity(0.09) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .frame(maxHeight: 350)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            Image(systemName: "note.text")
                .font(.system(size: 47, weight: .ultraLight))
                .foregroundStyle(.secondary)
                .frame(width: 74, height: 74)
                .background(.white.opacity(0.3), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Color.primary.opacity(0.08)))
                .padding(.bottom, 8)
            Text(tr("ai.chat.welcome"))
                .font(.system(size: 29, weight: .semibold))
            Text(tr(chat.attachedNotes.isEmpty
                    ? "ai.chat.subtitleNoNote" : "ai.chat.subtitle"))
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if providers.choices.isEmpty {
                Button(tr("ai.chat.configure"), action: openSettings)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 12)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(chat.messages) { message in
                        HStack(alignment: .top, spacing: 0) {
                            if message.role == "user" { Spacer(minLength: 60) }
                            VStack(alignment: .leading, spacing: 10) {
                                Text(message.role == "user"
                                     ? tr("ai.chat.you") : tr("ai.chat.assistant"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                if let titles = message.noteTitles, !titles.isEmpty {
                                    ForEach(titles.indices, id: \.self) { index in
                                        Label(titles[index], systemImage: "note.text")
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                            .foregroundStyle(.secondary)
                                    }
                                } else if let noteTitle = message.noteTitle {
                                    Label(noteTitle, systemImage: "note.text")
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                        .foregroundStyle(.secondary)
                                }
                                ForEach(message.fileNames ?? [], id: \.self) { name in
                                    Label(name, systemImage: "doc.text")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                ForEach(message.imageNames ?? [], id: \.self) { name in
                                    Label(name, systemImage: "photo")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                if message.text.isEmpty && chat.isSending {
                                    ProgressView().controlSize(.small)
                                } else {
                                    MarkdownMessageView(source: message.text)
                                }
                            }
                            .padding(15)
                            .frame(maxWidth: 640, alignment: .leading)
                            .background(message.role == "user"
                                        ? Color.accentColor.opacity(0.11) : Color.white.opacity(0.62),
                                        in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(Color.primary.opacity(0.07)))
                            if message.role != "user" { Spacer(minLength: 60) }
                        }
                        .id(message.id)
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, 16)
                .padding(.bottom, 25)
            }
            .onChange(of: chat.messages.count) { _, _ in
                if let last = chat.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: chat.messages.last?.text) { _, _ in
                if chat.isSending, let last = chat.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !chat.attachedNotes.isEmpty || !chat.attachedFiles.isEmpty ||
                !chat.attachedImages.isEmpty || chat.attachedSelection != nil {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(chat.attachedNotes.indices, id: \.self) { index in
                            attachment(title: chat.attachedNotes[index].title,
                                       symbol: "note.text") {
                                chat.attachedNotes.remove(at: index)
                            }
                        }
                        ForEach(chat.attachedFiles) { file in
                            attachment(title: file.name, symbol: "doc.text") {
                                chat.attachedFiles.removeAll { $0.id == file.id }
                            }
                        }
                        ForEach(chat.attachedImages) { image in
                            attachment(title: image.name, symbol: "photo") {
                                chat.attachedImages.removeAll { $0.id == image.id }
                            }
                        }
                        if chat.attachedSelection != nil {
                            attachment(title: tr("ai.chat.selection"),
                                       symbol: "text.quote") {
                                chat.attachedSelection = nil
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            ZStack(alignment: .topLeading) {
                if chat.draft.isEmpty {
                    Text(tr("ai.chat.placeholder"))
                        .font(.system(size: 15))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .padding(.top, 7)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $chat.draft)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .focused($draftFocused)
                    .popover(isPresented: $showMentions, arrowEdge: .top) {
                        NotesMentionPicker(
                            query: NotesMention.query(in: chat.draft) ?? "",
                            language: language,
                            highlightedID: $highlightedMentionID
                        ) { item in
                            attachMention(item)
                        }
                    }
            }
            .frame(height: 78)
            HStack(spacing: 10) {
                Menu {
                    Button(tr("ai.chat.addNote"), systemImage: "note.text") {
                        library.load()
                        showNoteAttachmentPicker = true
                    }
                    Button(tr("ai.chat.addFile"), systemImage: "doc") {
                        pickLocalFile()
                    }
                    Button(tr("ai.chat.addImage"), systemImage: "photo") {
                        pickImage()
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 33, height: 33)
                        .background(.white.opacity(0.5), in: Circle())
                }
                .buttonStyle(.plain)
                .help(tr("ai.chat.addAttachment"))
                .accessibilityLabel(tr("ai.chat.addAttachment"))
                .popover(isPresented: $showNoteAttachmentPicker, arrowEdge: .top) {
                    NoteAttachmentPicker(language: language) { item in
                        chat.attach(item)
                        showNoteAttachmentPicker = false
                    }
                }
                modelButton
                Spacer(minLength: 0)
                if let error = chat.errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .frame(maxWidth: 260, alignment: .trailing)
                }
                if chat.isSending { ProgressView().controlSize(.small) }
                Button {
                    Task { await chat.send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(canSend ? Color.accentColor : Color.gray.opacity(0.55),
                                    in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(tr("ai.chat.send"))
                .accessibilityLabel(tr("ai.chat.send"))
            }
        }
        .padding(17)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26)
            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 18, y: 7)
    }

    private func attachment(title: String, symbol: String,
                            remove: @escaping () -> Void) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(title).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(tr("ai.chat.removeAttachment"))
            .accessibilityLabel(tr("ai.chat.removeAttachment"))
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.57), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06)))
        .frame(maxWidth: 240, alignment: .leading)
    }

    private var canSend: Bool {
        (!chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
         !chat.attachedFiles.isEmpty || !chat.attachedImages.isEmpty) &&
            !chat.isSending && providers.selectedChoice != nil
    }

    private func pickLocalFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .pdf, .rtf, .json, .sourceCode,
                                     .commaSeparatedText, .html, .xml, .data]
        panel.allowsOtherFileTypes = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do { chat.attachedFiles.append(try AILocalFileAttachment(url: url)) }
            catch { chat.errorMessage = "\(url.lastPathComponent): \(error.localizedDescription)" }
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do { chat.attachedImages.append(try AIImageAttachment(url: url)) }
            catch { chat.errorMessage = "\(url.lastPathComponent): \(error.localizedDescription)" }
        }
    }

    private var mentionResults: [NotesSearchItem] {
        library.matches(NotesMention.query(in: chat.draft) ?? "", limit: 20)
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
        chat.attach(item)
        chat.draft = NotesMention.removingQuery(from: chat.draft)
        showMentions = false
        draftFocused = true
    }

    private var modelButton: some View {
        Button {
            showModelPicker.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "sparkles").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(providers.selectedChoice.map {
                        $0.model.name.isEmpty ? $0.model.modelID : $0.model.name
                    } ?? tr("ai.chat.noModel"))
                        .font(.system(size: 12, weight: .semibold))
                    if let choice = providers.selectedChoice {
                        Text(choice.provider.name)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: true, vertical: true)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.white.opacity(0.5), in: Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showModelPicker, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                if providers.choices.isEmpty {
                    Text(tr("ai.chat.noProviders"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(12)
                } else {
                    ForEach(providers.choices) { choice in
                        Button {
                            providers.selectedChoiceID = choice.id
                            showModelPicker = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(choice.model.name.isEmpty
                                         ? choice.model.modelID : choice.model.name)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(choice.provider.name)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if choice.id == providers.selectedChoice?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .frame(width: 225, alignment: .leading)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider()
                Button(tr("ai.chat.configure")) {
                    showModelPicker = false
                    openSettings()
                }
                .padding(9)
            }
            .padding(7)
        }
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}
