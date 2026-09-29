import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct AttachmentImagePreview: Identifiable {
    let id = UUID()
    let name: String
    let image: NSImage
}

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
    @State private var imagePreview: AttachmentImagePreview?
    @State private var attachmentError: String?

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
        .alert(tr("ai.chat.attachmentOpenFailed"), isPresented: Binding(
            get: { attachmentError != nil },
            set: { if !$0 { attachmentError = nil } }
        )) {
            Button("OK") { attachmentError = nil }
        } message: {
            Text(attachmentError ?? "")
        }
        .sheet(item: $imagePreview) { preview in
            VStack(spacing: 12) {
                HStack {
                    Text(preview.name).font(.headline).lineLimit(1)
                    Spacer()
                    Button(tr("ai.chat.closePreview")) { imagePreview = nil }
                }
                Image(nsImage: preview.image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(20)
            .frame(minWidth: 520, minHeight: 420)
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
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(chat.messages) { message in
                        messageRow(message)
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

    @ViewBuilder
    private func messageRow(_ message: AIChatEntry) -> some View {
        if message.role == "user" {
            VStack(alignment: .trailing, spacing: 10) {
                if let date = message.createdAt {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 3)
                }
                if hasAttachments(message) {
                    attachmentGallery(message)
                }
                if message.attachmentOnly != true {
                    Text(message.text)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Color.accentColor,
                                    in: RoundedRectangle(cornerRadius: 17))
                        .frame(maxWidth: 490, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            HStack(alignment: .top) {
                if message.text.isEmpty && chat.isSending {
                    typingIndicator
                } else {
                    MarkdownMessageView(source: message.text)
                        .padding(16)
                        .frame(maxWidth: 640, alignment: .leading)
                        .background(.white.opacity(0.72),
                                    in: RoundedRectangle(cornerRadius: 17))
                        .overlay(RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(Color.primary.opacity(0.06)))
                }
                Spacer(minLength: 60)
            }
        }
    }

    private var typingIndicator: some View {
        TimelineView(.animation(minimumInterval: 0.35)) { timeline in
            let active = Int(timeline.date.timeIntervalSinceReferenceDate * 3) % 3
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(Color.secondary.opacity(index == active ? 0.8 : 0.3))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 14)
            .background(.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private func hasAttachments(_ message: AIChatEntry) -> Bool {
        !(message.noteReferences ?? []).isEmpty ||
        !(message.fileReferences ?? []).isEmpty ||
        !(message.imageReferences ?? []).isEmpty ||
        !(message.noteTitles ?? []).isEmpty || message.noteTitle != nil ||
        !(message.fileNames ?? []).isEmpty || !(message.imageNames ?? []).isEmpty
    }

    private func attachmentGallery(_ message: AIChatEntry) -> some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 9) {
                    if let refs = message.noteReferences {
                        ForEach(refs.indices, id: \.self) { index in
                            let ref = refs[index]
                            previewCard(title: ref.title, detail: ref.preview,
                                        symbol: "note.text", enabled: true) {
                                openNote(ref)
                            }
                            .help(noteHelp(ref.title, ref.preview))
                        }
                    } else if let titles = message.noteTitles, !titles.isEmpty {
                        ForEach(titles.indices, id: \.self) { index in
                            previewCard(title: titles[index], detail: "",
                                        symbol: "note.text", enabled: false) {}
                        }
                    } else if let title = message.noteTitle {
                        previewCard(title: title, detail: "", symbol: "note.text",
                                    enabled: false) {}
                    }
                    if let refs = message.fileReferences {
                        ForEach(refs.indices, id: \.self) { index in
                            let ref = refs[index]
                            previewCard(title: ref.name, detail: ref.preview,
                                        symbol: "doc.text", enabled: true) {
                                openFile(ref.archivedPath ?? ref.path)
                            }
                            .help(noteHelp(ref.path, ref.preview))
                        }
                    } else {
                        ForEach((message.fileNames ?? []).indices, id: \.self) { index in
                            previewCard(title: message.fileNames?[index] ?? "", detail: "",
                                        symbol: "doc.text", enabled: false) {}
                        }
                    }
                    imageCards(message)
                }
                .frame(minWidth: geometry.size.width, alignment: .trailing)
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: 84)
    }

    @ViewBuilder
    private func imageCards(_ message: AIChatEntry) -> some View {
        if let refs = message.imageReferences {
            ForEach(refs.indices, id: \.self) { index in
                let ref = refs[index]
                imagePreviewCard(name: ref.name, dataURL: ref.thumbnailDataURL) {
                    openImage(ref)
                }
                .help(ref.path)
            }
        } else {
            ForEach((message.imageNames ?? []).indices, id: \.self) { index in
                let name = message.imageNames?[index] ?? ""
                let dataURLs = chat.legacyImageDataURLs(for: message.id)
                if dataURLs.indices.contains(index) {
                    imagePreviewCard(name: name, dataURL: dataURLs[index]) {
                        openImage(name: name, path: "", dataURL: dataURLs[index])
                    }
                } else {
                    previewCard(title: name, detail: "", symbol: "photo",
                                enabled: false) {}
                }
            }
        }
    }

    private func previewCard(title: String, detail: String, symbol: String,
                             enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.accentColor)
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(2)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 64, height: 64, alignment: .leading)
            .padding(7)
            .background(.white.opacity(0.85),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func imagePreviewCard(name: String, dataURL: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .bottom) {
                if let image = image(from: dataURL) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 78, height: 78)
                        .clipped()
                } else {
                    Image(systemName: "photo")
                        .frame(width: 78, height: 78)
                }
                Text(name)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.46))
            }
            .frame(width: 78, height: 78)
            .background(.white.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !chat.attachedNotes.isEmpty || !chat.attachedFiles.isEmpty ||
                !chat.attachedImages.isEmpty || chat.attachedSelection != nil {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(chat.attachedNotes.indices, id: \.self) { index in
                            attachment(title: chat.attachedNotes[index].title,
                                       symbol: "note.text",
                                       detail: noteHelp(chat.attachedNotes[index].title,
                                                        chat.attachedNotes[index].content)) {
                                chat.attachedNotes.remove(at: index)
                            }
                        }
                        ForEach(chat.attachedFiles) { file in
                            attachment(title: file.name, symbol: "doc.text",
                                       detail: noteHelp(file.url.path, file.text)) {
                                chat.attachedFiles.removeAll { $0.id == file.id }
                            }
                        }
                        ForEach(chat.attachedImages) { image in
                            pendingImage(image)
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

    private func attachment(title: String, symbol: String, detail: String = "",
                            remove: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.57),
                            in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color.primary.opacity(0.06)))
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .help(tr("ai.chat.removeAttachment"))
            .accessibilityLabel(tr("ai.chat.removeAttachment"))
            .offset(x: 5, y: -5)
        }
        .padding(5)
        .help(detail.isEmpty ? title : detail)
        .accessibilityLabel(title)
    }

    private func pendingImage(_ image: AIImageAttachment) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                openImage(name: image.name, path: image.url.path,
                          dataURL: image.dataURL)
            } label: {
                thumbnail(image.thumbnailDataURL, size: 40)
            }
            .buttonStyle(.plain)
            .help(image.url.path)
            Button {
                chat.attachedImages.removeAll { $0.id == image.id }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("ai.chat.removeAttachment"))
            .offset(x: 5, y: -5)
        }
        .padding(5)
    }

    private func thumbnail(_ dataURL: String, size: CGFloat) -> some View {
        Group {
            if let image = image(from: dataURL) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").resizable().scaledToFit()
                    .padding(15).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private func image(from dataURL: String) -> NSImage? {
        guard let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { return nil }
        return NSImage(data: data)
    }

    private func noteHelp(_ name: String, _ content: String) -> String {
        let snippet = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return snippet.isEmpty ? name : "\(name)\n\n\(snippet.prefix(200))"
    }

    private func openNote(_ reference: AIChatNoteReference) {
        Task {
            do {
                let id: String
                if let noteID = reference.noteID {
                    id = noteID
                } else {
                    let excerpt = String(reference.preview
                        .trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
                    let matches = try await NotesSearchService.load().filter {
                        $0.title == reference.title &&
                            !excerpt.isEmpty && $0.text.contains(excerpt)
                    }
                    guard matches.count == 1, let match = matches.first else {
                        attachmentError = tr("ai.chat.noteNotFound")
                        return
                    }
                    id = match.id
                }
                try await NotesSearchService.open(id)
            } catch {
                attachmentError = error.localizedDescription
            }
        }
    }

    private func openFile(_ path: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
            attachmentError = tr("ai.chat.fileNotFound")
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func openImage(_ reference: AIChatImageReference) {
        openImage(name: reference.name,
                  path: reference.archivedPath ?? reference.path,
                  dataURL: chat.imageDataURL(for: reference) ?? reference.thumbnailDataURL)
    }

    private func openImage(name: String, path: String, dataURL: String) {
        if FileManager.default.fileExists(atPath: path),
           let image = NSImage(contentsOfFile: path) {
            imagePreview = AttachmentImagePreview(name: name, image: image)
        } else if let image = image(from: dataURL) {
            imagePreview = AttachmentImagePreview(name: name, image: image)
        } else {
            attachmentError = tr("ai.chat.fileNotFound")
        }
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
            .contentShape(Capsule())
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
                            .contentShape(Rectangle())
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
