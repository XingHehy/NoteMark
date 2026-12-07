import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct AttachmentImagePreview: Identifiable {
    let id = UUID()
    let name: String
    let image: NSImage
}

private struct AttachmentTextPreview: Identifiable {
    let id = UUID()
    let title: String
    let symbol: String
    let tint: Color
    let content: String
    var selection: String? = nil
    var renderMarkdown: Bool = false
}

struct AIChatView: View {
    @ObservedObject var chat: AIChatModel
    @ObservedObject var providers = AIProviderStore.shared
    @ObservedObject private var library = NotesLibraryModel.shared
    let language: AppLanguage
    let openSettings: () -> Void
    let togglePin: () -> Void

    @Environment(\.colorScheme) private var colorScheme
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
    @State private var textPreview: AttachmentTextPreview?
    @State private var attachmentError: String?
    @State private var isDropTargeted = false

    private var isDark: Bool { colorScheme == .dark }
    private var canvasBackground: Color {
        isDark ? Color(red: 0.11, green: 0.11, blue: 0.125) : Color(nsColor: .windowBackgroundColor)
    }
    private var cardBackground: Color {
        isDark ? Color(red: 0.16, green: 0.16, blue: 0.18) : Color.white.opacity(0.94)
    }
    private var chipBackground: Color {
        isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.045)
    }
    private var pillBackground: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.05)
    }
    private var subtleBorder: Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }
    private var accentGold: Color {
        isDark ? Color(red: 0.94, green: 0.72, blue: 0.28) : Color(red: 0.78, green: 0.54, blue: 0.10)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !chat.messages.isEmpty {
                Divider().opacity(isDark ? 0.45 : 0.7)
            }
            if chat.messages.isEmpty { welcome } else { conversation }
            composer
                .padding(.horizontal, 26)
                .padding(.bottom, 25)
        }
        .frame(minWidth: 600, minHeight: 530)
        .background {
            ZStack {
                canvasBackground
                RadialGradient(
                    colors: [accentGold.opacity(isDark ? 0.045 : 0.03), .clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 420
                )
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
            Button(tr("startup.ok")) { attachmentError = nil }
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
        .sheet(item: $textPreview) { preview in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: preview.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(preview.tint)
                        .frame(width: 28, height: 28)
                        .background(preview.tint.opacity(isDark ? 0.20 : 0.14),
                                    in: RoundedRectangle(cornerRadius: 8))
                    Text(preview.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Button(tr("ai.chat.closePreview")) { textPreview = nil }
                }
                Divider()
                if let selection = preview.selection?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !selection.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(tr("ai.chat.selection"), systemImage: "text.quote")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        ViewThatFits(in: .vertical) {
                            Text(selection)
                                .font(.system(size: 12.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            ScrollView {
                                Text(selection)
                                    .font(.system(size: 12.5))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(height: 120)
                        }
                    }
                    .padding(12)
                    .background(Color.accentColor.opacity(isDark ? 0.12 : 0.08),
                                in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor.opacity(0.25)))
                }
                if !preview.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let bodySource: String = {
                        guard preview.renderMarkdown else { return preview.content }
                        let stripped = NotesSearchItem.strippingDuplicateTitle(
                            preview.content, title: preview.title
                        )
                        return stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? preview.content : stripped
                    }()
                    ScrollView {
                        Group {
                            if preview.renderMarkdown {
                                MarkdownMessageView(source: bodySource, baseFontSize: 13)
                            } else {
                                Text(bodySource)
                                    .font(.system(size: 13))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(14)
                    }
                    .background(chipBackground, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(subtleBorder))
                }
            }
            .padding(20)
            .frame(minWidth: 460, minHeight: 340)
        }
        .onChange(of: chat.draft) { _, draft in
            showMentions = NotesMention.query(in: draft) != nil
            highlightedMentionID = nil
            if showMentions { library.load() }
        }
        .onAppear {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
                let inChatWindow = event.window.map { window in
                    AppLanguage.allCases.contains { window.title == L10n.tr("ai.chat.title", language: $0) }
                } ?? false
                let canHandleChatPaste = draftFocused || (
                    inChatWindow && !showHistory && !showNoteAttachmentPicker &&
                        !showModelPicker && !showMentions &&
                        imagePreview == nil && textPreview == nil
                )
                if canHandleChatPaste,
                   modifiers == [.command],
                   (event.charactersIgnoringModifiers?.lowercased() == "v" || event.keyCode == 9),
                   handlePasteFromPasteboard() {
                    draftFocused = true
                    return nil
                }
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
        HStack(spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .foregroundStyle(accentGold)
                Text("NoteMark AI")
                    .foregroundStyle(.primary)
            }
            .font(.system(size: 15, weight: .semibold))
            Spacer()
            Button {
                showHistory.toggle()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .frame(width: 32, height: 32)
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .help(tr("ai.chat.history"))
            .accessibilityLabel(tr("ai.chat.history"))
            .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                historyPopover
            }
            Button {
                chat.newConversation()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 32, height: 32)
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .help(tr("ai.chat.newConversation"))
            .accessibilityLabel(tr("ai.chat.newConversation"))
            .disabled(chat.isSending)
            Button(action: togglePin) {
                Image(systemName: chat.keepsWindowOnTop ? "pin.fill" : "pin")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(chat.keepsWindowOnTop
                                     ? Color.accentColor : Color.secondary)
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .help(tr(chat.keepsWindowOnTop
                     ? "ai.chat.unpin" : "ai.chat.pin"))
            .accessibilityLabel(tr(chat.keepsWindowOnTop
                                   ? "ai.chat.unpin" : "ai.chat.pin"))
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .frame(width: 32, height: 32)
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .help(tr("ai.chat.configure"))
            .accessibilityLabel(tr("ai.chat.configure"))
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.horizontal, 28)
        .padding(.top, 10)
        .padding(.bottom, 8)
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
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(accentGold)
                .frame(width: 72, height: 72)
                .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(subtleBorder))
                .shadow(color: .black.opacity(isDark ? 0.28 : 0.06), radius: 12, y: 4)
                .padding(.bottom, 8)
            Text(tr("ai.chat.welcome"))
                .font(.system(size: 28, weight: .semibold))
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
                        .background(cardBackground,
                                    in: RoundedRectangle(cornerRadius: 17))
                        .overlay(RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(subtleBorder))
                        .shadow(color: .black.opacity(isDark ? 0.18 : 0.04), radius: 8, y: 2)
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
                        .fill(Color.secondary.opacity(index == active ? 0.85 : 0.3))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 14)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17)
                .strokeBorder(subtleBorder))
        }
    }

    private func hasAttachments(_ message: AIChatEntry) -> Bool {
        !(message.noteReferences ?? []).isEmpty ||
        !(message.fileReferences ?? []).isEmpty ||
        !(message.imageReferences ?? []).isEmpty ||
        !(message.noteTitles ?? []).isEmpty || message.noteTitle != nil ||
        !(message.fileNames ?? []).isEmpty || !(message.imageNames ?? []).isEmpty ||
        message.selectionPreview != nil
    }

    private func attachmentGallery(_ message: AIChatEntry) -> some View {
        let selectionSnippet = message.selectionPreview
            .map { collapsedSnippet($0) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let hasNoteCard = !(message.noteReferences ?? []).isEmpty ||
            !(message.noteTitles ?? []).isEmpty ||
            message.noteTitle != nil
        return GeometryReader { geometry in
            ScrollView(.horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    if let refs = message.noteReferences, !refs.isEmpty {
                        ForEach(refs.indices, id: \.self) { index in
                            let ref = refs[index]
                            let cardSelection = index == 0 ? selectionSnippet : nil
                            let rawSelection = index == 0 ? message.selectionPreview : nil
                            previewCard(title: ref.title.isEmpty ? tr("ai.chat.currentNote") : ref.title,
                                        detail: noteCardSubtitle(title: ref.title, content: ref.preview),
                                        selectionDetail: cardSelection,
                                        symbol: "note.text",
                                        tint: accentGold,
                                        enabled: true) {
                                openNote(ref)
                            }
                            .help(noteHelp(ref.title, ref.preview, selection: rawSelection))
                        }
                    } else if let titles = message.noteTitles, !titles.isEmpty {
                        ForEach(titles.indices, id: \.self) { index in
                            let cardSelection = index == 0 ? selectionSnippet : nil
                            previewCard(title: titles[index],
                                        detail: tr("ai.chat.noteBadge"),
                                        selectionDetail: cardSelection,
                                        symbol: "note.text",
                                        tint: accentGold,
                                        enabled: false) {}
                        }
                    } else if let title = message.noteTitle {
                        previewCard(title: title,
                                    detail: tr("ai.chat.noteBadge"),
                                    selectionDetail: selectionSnippet,
                                    symbol: "note.text",
                                    tint: accentGold,
                                    enabled: false) {}
                    } else if let selection = message.selectionPreview {
                        previewCard(title: tr("ai.chat.selection"),
                                    detail: "",
                                    selectionDetail: selectionSnippet,
                                    symbol: "text.quote",
                                    tint: .accentColor,
                                    enabled: true) {
                            textPreview = AttachmentTextPreview(
                                title: tr("ai.chat.selection"),
                                symbol: "text.quote",
                                tint: .accentColor,
                                content: "",
                                selection: selection
                            )
                        }
                        .help(selection)
                    }
                    if let refs = message.fileReferences {
                        ForEach(refs.indices, id: \.self) { index in
                            let ref = refs[index]
                            previewCard(title: ref.name,
                                        detail: collapsedSnippet(ref.preview),
                                        symbol: "doc.text",
                                        tint: .teal,
                                        enabled: true) {
                                openFile(ref.archivedPath ?? ref.path)
                            }
                            .help(noteHelp(ref.path, ref.preview))
                        }
                    } else {
                        ForEach((message.fileNames ?? []).indices, id: \.self) { index in
                            previewCard(title: message.fileNames?[index] ?? "",
                                        detail: "",
                                        symbol: "doc.text",
                                        tint: .teal,
                                        enabled: false) {}
                        }
                    }
                    imageCards(message)
                }
                .frame(minWidth: geometry.size.width, alignment: .trailing)
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: hasNoteCard || !(message.fileNames ?? []).isEmpty || !(message.imageNames ?? []).isEmpty || message.selectionPreview != nil ? 62 : 0)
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
                                tint: .blue, enabled: false) {}
                }
            }
        }
    }

    private func previewCard(title: String, detail: String, selectionDetail: String? = nil,
                             symbol: String, tint: Color, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(isDark ? 0.20 : 0.14),
                                in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    cardSubtitleLine(subtitle: detail, selectionDetail: selectionDetail)
                }
            }
            .frame(minWidth: 140, maxWidth: 220, alignment: .leading)
            .frame(height: 50)
            .padding(.horizontal, 10)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(subtleBorder))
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
                        .frame(width: 68, height: 50)
                        .clipped()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                        .frame(width: 68, height: 50)
                }
                Text(name)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.55))
            }
            .frame(width: 68, height: 50)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(subtleBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !chat.attachedNotes.isEmpty || !chat.attachedFiles.isEmpty ||
                !chat.attachedImages.isEmpty || chat.attachedSelection != nil {
                let pendingSelection = chat.attachedSelection
                    .map { collapsedSnippet($0) }
                    .flatMap { $0.isEmpty ? nil : $0 }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(chat.attachedNotes.indices, id: \.self) { index in
                            let note = chat.attachedNotes[index]
                            let displayTitle = note.title.isEmpty ? tr("ai.chat.currentNote") : note.title
                            let chipSelection = index == 0 ? pendingSelection : nil
                            let rawSelection = index == 0 ? chat.attachedSelection : nil
                            referenceChip(
                                title: displayTitle,
                                subtitle: noteCardSubtitle(title: note.title, content: note.content),
                                selectionDetail: chipSelection,
                                symbol: "note.text",
                                tint: accentGold,
                                helpText: noteHelp(displayTitle, note.content, selection: rawSelection),
                                inspect: {
                                    textPreview = AttachmentTextPreview(
                                        title: displayTitle,
                                        symbol: "note.text",
                                        tint: accentGold,
                                        content: note.content,
                                        selection: rawSelection,
                                        renderMarkdown: true
                                    )
                                },
                                remove: {
                                    chat.attachedNotes.remove(at: index)
                                    if index == 0 {
                                        chat.attachedSelection = nil
                                    }
                                }
                            )
                        }
                        if chat.attachedNotes.isEmpty, let rawSelection = chat.attachedSelection {
                            let fallbackTitle = chat.currentNoteTitle ?? tr("ai.chat.selection")
                            referenceChip(
                                title: fallbackTitle,
                                subtitle: "",
                                selectionDetail: pendingSelection,
                                symbol: "note.text",
                                tint: accentGold,
                                helpText: noteHelp(fallbackTitle, "", selection: rawSelection),
                                inspect: {
                                    textPreview = AttachmentTextPreview(
                                        title: fallbackTitle,
                                        symbol: "note.text",
                                        tint: accentGold,
                                        content: "",
                                        selection: rawSelection
                                    )
                                },
                                remove: {
                                    chat.attachedSelection = nil
                                }
                            )
                        }
                        ForEach(chat.attachedFiles) { file in
                            let snippet = collapsedSnippet(file.text)
                            referenceChip(
                                title: file.name,
                                subtitle: snippet.isEmpty ? file.url.deletingLastPathComponent().lastPathComponent : snippet,
                                symbol: "doc.text",
                                tint: .teal,
                                helpText: noteHelp(file.url.path, file.text),
                                inspect: {
                                    textPreview = AttachmentTextPreview(
                                        title: file.name,
                                        symbol: "doc.text",
                                        tint: .teal,
                                        content: file.text
                                    )
                                },
                                remove: {
                                    chat.attachedFiles.removeAll { $0.id == file.id }
                                }
                            )
                        }
                        ForEach(chat.attachedImages) { image in
                            pendingImage(image)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            ZStack(alignment: .topLeading) {
                if chat.draft.isEmpty {
                    Text(tr("ai.chat.placeholder"))
                        .font(.system(size: 15))
                        .foregroundStyle(Color.secondary.opacity(isDark ? 0.78 : 0.65))
                        .padding(.leading, 5)
                        .padding(.top, 7)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $chat.draft)
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)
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
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 33, height: 33)
                        .background(pillBackground, in: Circle())
                        .overlay(Circle().strokeBorder(subtleBorder))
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
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(canSend ? .white : Color.secondary.opacity(0.7))
                        .frame(width: 34, height: 34)
                        .background(canSend ? Color.accentColor
                                    : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)),
                                    in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(tr("ai.chat.send"))
                .accessibilityLabel(tr("ai.chat.send"))
            }
        }
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22)
            .strokeBorder(isDropTargeted
                          ? Color.accentColor
                          : (draftFocused
                             ? Color.accentColor.opacity(isDark ? 0.6 : 0.45)
                             : subtleBorder),
                          lineWidth: isDropTargeted ? 1.8 : 1))
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted, perform: handleDrop)
        .shadow(color: .black.opacity(isDark ? 0.35 : 0.08), radius: 18, y: 6)
    }

    private func referenceChip(title: String, subtitle: String, selectionDetail: String? = nil,
                               symbol: String, tint: Color, helpText: String,
                               inspect: @escaping () -> Void,
                               remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: inspect) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tint)
                        .frame(width: 26, height: 26)
                        .background(tint.opacity(isDark ? 0.20 : 0.14),
                                    in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        cardSubtitleLine(subtitle: subtitle, selectionDetail: selectionDetail)
                    }
                    .frame(minWidth: 56, maxWidth: 155, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(Color.primary.opacity(isDark ? 0.12 : 0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help(tr("ai.chat.removeAttachment"))
            .accessibilityLabel(tr("ai.chat.removeAttachment"))
        }
        .frame(height: 44)
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .background(chipBackground, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11)
            .strokeBorder(subtleBorder))
        .help(helpText)
        .accessibilityLabel(title)
    }

    private func pendingImage(_ image: AIImageAttachment) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                openImage(name: image.name, path: image.url?.path ?? "",
                          dataURL: image.dataURL)
            } label: {
                thumbnail(image.thumbnailDataURL, size: 44)
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(subtleBorder))
            }
            .buttonStyle(.plain)
            .help(image.url?.path ?? image.name)
            Button {
                chat.attachedImages.removeAll { $0.id == image.id }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(Color.black.opacity(0.68), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("ai.chat.removeAttachment"))
            .offset(x: 4, y: -4)
        }
        .padding(.top, 4)
        .padding(.trailing, 4)
    }

    private func thumbnail(_ dataURL: String, size: CGFloat) -> some View {
        Group {
            if let image = image(from: dataURL) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").resizable().scaledToFit()
                    .padding(12).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func collapsedSnippet(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func noteCardSubtitle(title: String, content: String) -> String {
        let joined = NotesSearchItem.makePreviewSnippet(title: title, content: content)
        return joined.isEmpty ? tr("ai.chat.noteBadge") : joined
    }

    private func image(from dataURL: String) -> NSImage? {
        guard let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { return nil }
        return NSImage(data: data)
    }

    @ViewBuilder
    private func cardSubtitleLine(subtitle: String, selectionDetail: String?) -> some View {
        if let selectionDetail, !selectionDetail.isEmpty {
            HStack(spacing: 3) {
                Image(systemName: "text.quote")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("“\(selectionDetail)”")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else if !subtitle.isEmpty {
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func noteHelp(_ name: String, _ content: String, selection: String? = nil) -> String {
        var parts: [String] = [name]
        if let selection {
            let trimmedSelection = selection.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSelection.isEmpty {
                parts.append("“\(trimmedSelection.prefix(160))”")
            }
        }
        let snippet = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !snippet.isEmpty {
            parts.append(String(snippet.prefix(200)))
        }
        return parts.joined(separator: "\n\n")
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
            !chat.isSending && chat.currentChoice != nil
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
            catch { chat.errorMessage = "\(url.lastPathComponent): \(AIErrorMessage.text(error, language: language))" }
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do { chat.attachedImages.append(try AIImageAttachment(url: url)) }
            catch { chat.errorMessage = "\(url.lastPathComponent): \(AIErrorMessage.text(error, language: language))" }
        }
    }

    private func appendImported(
        files: [AILocalFileAttachment],
        images: [AIImageAttachment],
        errors: [String]
    ) {
        var addedAny = false
        for file in files where !chat.attachedFiles.contains(where: { $0.url == file.url }) {
            chat.attachedFiles.append(file)
            addedAny = true
        }
        for image in images {
            if let url = image.url, chat.attachedImages.contains(where: { $0.url == url }) {
                continue
            }
            chat.attachedImages.append(image)
            addedAny = true
        }
        if let firstError = errors.first {
            chat.errorMessage = firstError
        } else if addedAny {
            chat.errorMessage = nil
        }
    }

    private func attachURLs(_ urls: [URL]) {
        let result = AIPasteboardImporter.importURLs(urls)
        appendImported(files: result.files, images: result.images, errors: result.errors)
    }

    private func attachImageData(_ data: Data) {
        do {
            let image = try AIPasteboardImporter.importImageData(data)
            appendImported(files: [], images: [image], errors: [])
        } catch {
            chat.errorMessage = AIErrorMessage.text(error, language: language)
        }
    }

    private func handlePasteFromPasteboard() -> Bool {
        switch AIPasteboardImporter.importAttachments(from: .general) {
        case .none:
            return false
        case .imported(let files, let images, let errors):
            appendImported(files: files, images: images, errors: errors)
            return true
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let validProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) ||
                $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard !validProviders.isEmpty else { return false }
        for provider in validProviders {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                    let droppedURL: URL?
                    if let url = item as? URL {
                        droppedURL = url
                    } else if let data = item as? Data {
                        droppedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let nsURL = item as? NSURL {
                        droppedURL = nsURL as URL
                    } else {
                        droppedURL = nil
                    }
                    let errorMessage = error?.localizedDescription
                    Task { @MainActor in
                        if let droppedURL {
                            attachURLs([droppedURL])
                        } else if let errorMessage {
                            chat.errorMessage = errorMessage
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                    let errorMessage = error?.localizedDescription
                    Task { @MainActor in
                        if let data {
                            attachImageData(data)
                        } else if let errorMessage {
                            chat.errorMessage = errorMessage
                        }
                    }
                }
            }
        }
        return true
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
                Image(systemName: "sparkles")
                    .foregroundStyle(accentGold)
                VStack(alignment: .leading, spacing: 0) {
                    Text(chat.currentChoice.map {
                        $0.model.name.isEmpty ? $0.model.modelID : $0.model.name
                    } ?? tr("ai.chat.noModel"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    if let choice = chat.currentChoice {
                        Text(choice.provider.name)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: true, vertical: true)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(pillBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(subtleBorder))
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
                            chat.selectModel(choice.id)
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
                                if choice.id == chat.currentChoice?.id {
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
