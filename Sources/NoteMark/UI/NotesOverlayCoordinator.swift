import AppKit
import Combine
import CoreGraphics
import SwiftUI

@MainActor
private final class SelectionResultSession {
    let context: EditingContext
    let anchor: SelectionResultAnchor
    let panel: NSPanel
    let chat: AIChatModel

    init(context: EditingContext, anchor: SelectionResultAnchor,
         panel: NSPanel, chat: AIChatModel) {
        self.context = context
        self.anchor = anchor
        self.panel = panel
        self.chat = chat
    }
}

@MainActor
final class NotesOverlayCoordinator: NSObject, NSWindowDelegate {
    private weak var model: AppModel?
    private var currentContext: EditingContext?
    private var toolbarContext: EditingContext?
    private var toolbarPanel: NSPanel?
    private var selectionPanel: NSPanel?
    private var selectionResultPanel: NSPanel?
    private var selectionResults: [SelectionResultSession] = []
    private var outlinePanel: NSPanel?
    private var chatWindow: NSWindow?
    private var quickOpenWindow: NSWindow?
    private var miniPanel: NSPanel?
    private var miniResultPanel: NSPanel?
    private var miniModel: MiniAIModel?
    private var miniReplyObserver: AnyCancellable?
    private var miniOutsideClickMonitor: Any?
    private var miniSourceContext: EditingContext?
    private var miniSourceValue: String?
    private var exporting = false
    private var applyingSelectionFont = false
    var isApplyingSelectionFormat: Bool { applyingSelectionFont }
    private var chat = AIChatModel()
    private var lastSelectionContext: EditingContext?
    private let selectionFormats = NotesSelectionFormats()
    private var selectionFormatTask: Task<Void, Never>?
    private var nextSelectionFormatRead: TimeInterval = 0

    var chatIsVisible: Bool {
        chatWindow?.isVisible == true || quickOpenWindow?.isVisible == true ||
            miniPanel?.isVisible == true
    }

    init(model: AppModel) {
        self.model = model
    }

    func update(context: EditingContext) {
        guard !exporting else { return }
        if let source = miniSourceContext, miniPanel?.isVisible == true,
           (source.pid != context.pid || !CFEqual(source.element, context.element) ||
            miniSourceValue != context.value) {
            closeMiniAsk()
        }
        currentContext = context
        toolbarContext = context
        if let editorRect = context.isInTableCell ? context.windowRect : context.elementRect {
            showToolbar(at: editorRect, windowRect: context.windowRect)
        } else {
            toolbarPanel?.orderOut(nil)
        }

        if let table = context.tableSelection {
            showSelectionPalette(at: table.bounds, context: context)
            hideSelectionResult()
        } else if context.selectedRange.length > 0, let selectionRect = context.selectionRect,
           selectionRect.width > 0, selectionRect.height > 0 {
            showSelectionPalette(at: selectionRect, context: context)
            if let matching = selectionResults.last(where: {
                sameEditor($0.context, context) &&
                    $0.anchor.matches(value: context.value,
                                      range: context.selectedRange,
                                      selectedText: context.selectedText)
            }) {
                restoreSelectionResult(matching, context: context)
            } else {
                hideSelectionResult()
            }
        } else {
            selectionPanel?.orderOut(nil)
            if lastSelectionContext != nil { invalidateSelectionFormats(clear: true) }
            lastSelectionContext = nil
            hideSelectionResult()
        }
    }

    func hideFloatingPanels() {
        toolbarPanel?.orderOut(nil)
        selectionPanel?.orderOut(nil)
        outlinePanel?.orderOut(nil)
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if frontmost != Bundle.main.bundleIdentifier { hideSelectionResult() }
        if miniPanel?.isVisible == true,
           (NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").isEmpty ||
            (frontmost != "com.apple.Notes" && frontmost != Bundle.main.bundleIdentifier)) {
            closeMiniAsk()
        }
        invalidateSelectionFormats(clear: true)
        lastSelectionContext = nil
        currentContext = nil
    }

    func handleNotesTerminated() {
        hideFloatingPanels()
        toolbarContext = nil
        if miniPanel?.isVisible == true { closeMiniAsk() }
        for session in selectionResults { session.panel.orderOut(nil) }
        selectionResults.removeAll()
        selectionResultPanel = nil
    }

    private func showToolbar(at rect: CGRect, windowRect: CGRect?) {
        let size = NSSize(width: 136, height: 44)
        if toolbarPanel == nil {
            let panel = makePanel(size: size)
            panel.contentView = NSHostingView(rootView: NotesCornerToolbar(
                language: model?.language ?? .system,
                outline: { [weak self] in self?.toggleOutline() },
                ai: { [weak self] in self?.showChat(selection: nil, instruction: nil) },
                documentAction: { [weak self] action in
                    self?.performDocumentAction(action)
                }
            ))
            toolbarPanel = panel
        }
        guard let panel = toolbarPanel else { return }
        let editor = cocoaRect(rect)
        let window = windowRect.map(cocoaRect)
        let frame = window.map { editor.intersection($0) } ?? editor
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? frame
        let visible = frame.intersection(screen)
        guard !visible.isNull, visible.width >= size.width + 24,
              visible.height >= size.height + 24 else {
            panel.orderOut(nil)
            return
        }
        let origin = NSPoint(x: visible.maxX - size.width - 12,
                             y: visible.minY + 12)
        panel.setFrameOrigin(origin)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func showSelectionPalette(at rect: CGRect, context: EditingContext) {
        let rows = SelectionPaletteConfiguration.shared.rows
        guard rows.contains(where: { !$0.isEmpty }) else {
            selectionPanel?.orderOut(nil)
            return
        }
        let size = SelectionPaletteLayout.panelSize(rows: rows)
        let selectionChanged: Bool
        if let previous = lastSelectionContext {
            selectionChanged = !sameSelection(previous, context)
        } else {
            selectionChanged = true
        }
        if selectionPanel == nil || selectionChanged {
            invalidateSelectionFormats(clear: true)
            selectionPanel?.orderOut(nil)
            let panel = makePanel(size: size)
            panel.contentView = NSHostingView(rootView: NotesSelectionPalette(
                formats: selectionFormats,
                isInTableCell: context.isInTableCell || context.tableSelection != nil,
                isTableBlock: context.tableSelection != nil,
                language: model?.language ?? .system,
                format: { [weak self] action in self?.apply(action, to: context) },
                ai: { [weak self] action in
                    self?.performSelectionAI(action, context: context)
                }
            ))
            selectionPanel = panel
            lastSelectionContext = context
        }
        guard let panel = selectionPanel else { return }
        if panel.frame.size != size { panel.setContentSize(size) }
        let frame = cocoaRect(rect)
        let window = context.windowRect.map(cocoaRect)
        if let window, !window.intersects(frame) {
            panel.orderOut(nil)
            return
        }
        let bounds = window ?? NSScreen.main?.visibleFrame ?? frame
        let below = NSPoint(x: frame.midX - size.width / 2,
                            y: frame.minY - size.height - 8)
        let proposed = below.y >= bounds.minY + 8 ? below : NSPoint(
            x: below.x, y: frame.maxY + 8
        )
        let origin = boundedOrigin(proposed, size: size, bounds: bounds)
        panel.setFrameOrigin(origin)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if context.tableSelection == nil { refreshSelectionFormats(for: context) }
    }

    private func invalidateSelectionFormats(clear: Bool) {
        selectionFormatTask?.cancel()
        selectionFormatTask = nil
        nextSelectionFormatRead = 0
        if clear, !selectionFormats.states.isEmpty { selectionFormats.states = [:] }
    }

    private func refreshSelectionFormats(for context: EditingContext) {
        let now = ProcessInfo.processInfo.systemUptime
        guard selectionFormatTask == nil, now >= nextSelectionFormatRead else { return }
        nextSelectionFormatRead = now + 0.45
        let request = SelectionFormatSamples.Request(
            element: context.element, range: context.selectedRange, text: context.selectedText,
            includeRTF: !context.isInTableCell && context.tableSelection == nil
        )
        selectionFormatTask = Task { [weak self] in
            // Selecting by drag can produce several ranges in quick succession.
            try? await Task.sleep(for: .milliseconds(65))
            guard !Task.isCancelled else { return }
            let samples = await Task.detached(priority: .userInitiated) { request.read() }.value
            guard !Task.isCancelled, let self else { return }
            self.selectionFormatTask = nil
            guard let current = self.lastSelectionContext, self.sameSelection(current, context),
                  self.selectionPanel?.isVisible == true else { return }
            let states = SelectionFormatStateReader.states(in: samples.values)
            if states != self.selectionFormats.states { self.selectionFormats.states = states }
        }
    }

    private func toggleOutline() {
        if outlinePanel?.isVisible == true {
            outlinePanel?.orderOut(nil)
            return
        }
        guard let currentContext,
              let context = NotesContextMonitor().documentContext(for: currentContext),
              let toolbar = toolbarPanel else { return }
        let entries = NotesOutline.entries(in: context)
        let size = NSSize(width: 300, height: 330)
        let panel = makePanel(size: size)
        panel.contentView = NSHostingView(rootView: NotesOutlinePanel(
            entries: entries,
            language: model?.language ?? .system,
            select: { [weak self] entry in
                guard let self, let active = self.currentContext,
                      let current = NotesContextMonitor().documentContext(for: active),
                      self.sameEditor(context, current), context.value == current.value else { return }
                _ = AXHelpers.setSelectedRange(
                    NSRange(location: entry.range.location, length: 0), in: current.element
                )
                self.outlinePanel?.orderOut(nil)
            },
            close: { [weak self] in self?.outlinePanel?.orderOut(nil) }
        ))
        outlinePanel?.orderOut(nil)
        outlinePanel = panel
        panel.setFrameOrigin(visibleOrigin(
            NSPoint(x: toolbar.frame.maxX - size.width,
                    y: toolbar.frame.maxY + 8), size: size
        ))
        panel.orderFrontRegardless()
    }

    func showOutlineFromSlash(context: EditingContext) {
        currentContext = context
        toggleOutline()
    }

    private func sameSelection(_ lhs: EditingContext, _ rhs: EditingContext) -> Bool {
        sameEditor(lhs, rhs) &&
            lhs.tableSelection == rhs.tableSelection &&
            lhs.value == rhs.value && lhs.selectedRange == rhs.selectedRange &&
            lhs.selectedText == rhs.selectedText
    }

    private func sameEditor(_ lhs: EditingContext, _ rhs: EditingContext) -> Bool {
        lhs.pid == rhs.pid && CFEqual(lhs.element, rhs.element)
    }

    private func hideSelectionResult() {
        selectionResultPanel?.orderOut(nil)
        selectionResultPanel = nil
    }

    private func dismissSelectionResult(_ panel: NSPanel) {
        panel.orderOut(nil)
        selectionResults.removeAll { $0.panel === panel }
        if selectionResultPanel === panel { selectionResultPanel = nil }
    }

    private func restoreSelectionResult(_ session: SelectionResultSession,
                                        context: EditingContext) {
        guard selectionResultPanel !== session.panel || !session.panel.isVisible else { return }
        hideSelectionResult()
        positionSelectionResult(session.panel, context: context)
        selectionResultPanel = session.panel
        session.panel.orderFrontRegardless()
    }

    private func performSelectionAI(_ action: SelectionPaletteAction,
                                    context: EditingContext) {
        selectionPanel?.orderOut(nil)
        let note = AINoteAttachment(text: context.value)
        let actionChat = AIChatModel()
        if action == .ask {
            actionChat.prepare(note: note, selection: context.selectedText)
            showChatWindow(for: actionChat)
            return
        }
        let language = model?.language ?? .system
        let prompt = L10n.tr("ai.prompt.\(action.rawValue)", language: language)
        actionChat.prepare(note: note, selection: context.selectedText, instruction: prompt)
        if let quickAction = AIQuickAction(rawValue: action.rawValue) {
            actionChat.preferModel(AIProviderStore.shared.choice(for: quickAction)?.id)
        }
        showSelectionResult(action: action, context: context, chat: actionChat)
        Task {
            if let note, NotesSearchService.useNotesDatabase,
               let item = await enrichedDatabaseNote(matching: note.content, title: note.title) {
                actionChat.attachedNotes = [AINoteAttachment(item: item)]
            }
            await actionChat.send()
        }
    }

    private func showSelectionResult(action: SelectionPaletteAction,
                                     context: EditingContext, chat actionChat: AIChatModel) {
        hideSelectionResult()
        guard context.selectionRect != nil,
              let anchor = SelectionResultAnchor(
                value: context.value, range: context.selectedRange,
                selectedText: context.selectedText
              ) else { return }
        let size = selectionResultSize(context: context)
        let panel = makePanel(size: size)
        panel.contentView = NSHostingView(rootView: SelectionAIResultView(
            chat: actionChat, action: action, language: model?.language ?? .system,
            width: size.width,
            close: { [weak self, weak panel] in
                if let panel { self?.dismissSelectionResult(panel) }
            },
            continueChat: { [weak self] in
                self?.hideSelectionResult()
                self?.showChatWindow(for: actionChat)
            }
        ))
        positionSelectionResult(panel, context: context)
        selectionResults.append(SelectionResultSession(
            context: context, anchor: anchor, panel: panel, chat: actionChat
        ))
        if selectionResults.count > 20 {
            let old = selectionResults.removeFirst()
            old.panel.orderOut(nil)
        }
        selectionResultPanel = panel
        panel.orderFrontRegardless()
    }

    private func selectionResultSize(context: EditingContext) -> NSSize {
        let editor = context.elementRect.map(cocoaRect)
            ?? context.windowRect.map(cocoaRect)
            ?? NSScreen.main?.visibleFrame ?? .zero
        let width = max(280, min(470, editor.width - 24))
        return NSSize(width: width, height: 330)
    }

    private func positionSelectionResult(_ panel: NSPanel, context: EditingContext) {
        guard let rect = context.selectionRect else { return }
        let size = panel.frame.size
        let selection = selectionPanel?.frame ?? cocoaRect(rect)
        let editor = context.elementRect.map(cocoaRect)
            ?? context.windowRect.map(cocoaRect) ?? selection
        let bounds = context.windowRect.map(cocoaRect)
            ?? NSScreen.main?.visibleFrame ?? editor
        let x = max(editor.minX + 10,
                    min(selection.midX - size.width / 2,
                        editor.maxX - size.width - 10))
        let below = NSPoint(x: x, y: selection.minY - size.height - 8)
        let above = NSPoint(x: x, y: selection.maxY + 8)
        let proposed = below.y >= bounds.minY + 8 ? below : above
        panel.setFrameOrigin(boundedOrigin(proposed, size: size, bounds: bounds))
    }

    func showChat(selection: String?, instruction: String?, context: EditingContext? = nil) {
        selectionPanel?.orderOut(nil)
        outlinePanel?.orderOut(nil)
        let note = (context ?? currentContext).flatMap { AINoteAttachment(text: $0.value) }
        chat.prepare(note: note, selection: selection, instruction: instruction)
        showChatWindow()
    }

    private func showChatWindow(for conversation: AIChatModel? = nil) {
        hideSelectionResult()
        if miniPanel?.isVisible == true { closeMiniAsk() }
        if let conversation, chat !== conversation {
            chat = conversation
            if let window = chatWindow {
                window.contentViewController = NSHostingController(rootView: chatContent())
                window.level = chat.keepsWindowOnTop ? .floating : .normal
            }
        }
        if chatWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 690),
                styleMask: [.titled, .closable, .miniaturizable, .resizable,
                            .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = L10n.tr("ai.chat.title", language: model?.language ?? .system)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.minSize = NSSize(width: 600, height: 530)
            window.level = chat.keepsWindowOnTop ? .floating : .normal
            window.contentViewController = NSHostingController(rootView: chatContent())
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            chatWindow = window
        }
        NSApplication.shared.setActivationPolicy(.regular)
        chatWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func chatContent() -> AIChatView {
        AIChatView(
            chat: chat, language: model?.language ?? .system,
            openSettings: { [weak self] in self?.model?.showSettings(tab: .ai) },
            togglePin: { [weak self] in self?.toggleChatPin() }
        )
    }

    private func toggleChatPin() {
        chat.keepsWindowOnTop.toggle()
        chatWindow?.level = chat.keepsWindowOnTop ? .floating : .normal
    }

    func showQuickOpen() {
        if quickOpenWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 500),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = L10n.tr("quickOpen.title", language: model?.language ?? .system)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentViewController = NSHostingController(rootView: NotesQuickOpenView(
                language: model?.language ?? .system,
                open: { [weak self] item in self?.openNote(item) },
                close: { [weak self] in self?.quickOpenWindow?.close() }
            ))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            quickOpenWindow = window
        }
        NotesLibraryModel.shared.load(force: true)
        NSApplication.shared.setActivationPolicy(.regular)
        quickOpenWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func openNote(_ item: NotesSearchItem) {
        quickOpenWindow?.close()
        Task {
            do {
                try await NotesSearchService.open(item.id)
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.tr(
                    "quickOpen.openFailed", language: model?.language ?? .system
                )
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    func showMiniAsk(context: EditingContext, noteText: String) {
        closeMiniAsk()
        let ask = MiniAIModel(currentNote: AINoteAttachment(text: noteText))
        let panel = MiniAskPanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 88),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: MiniAskView(
            model: ask, language: model?.language ?? .system,
            settings: { [weak self] in
                self?.closeMiniAsk()
                self?.model?.showSettings(tab: .ai)
            },
            close: { [weak self] in self?.closeMiniAsk() }
        ))
        let caret = context.selectionRect.map(cocoaRect)
            ?? context.elementRect.map(cocoaRect)
            ?? NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(visibleOrigin(
            NSPoint(x: caret.minX, y: caret.minY - panel.frame.height - 9),
            size: panel.frame.size
        ))
        miniModel = ask
        miniPanel = panel
        miniSourceContext = context
        miniSourceValue = noteText
        miniReplyObserver = Publishers.CombineLatest3(
            ask.$isSending, ask.$response, ask.$errorMessage
        ).dropFirst().sink { [weak self] sending, response, error in
            guard let self else { return }
            if sending || !response.isEmpty || error != nil {
                self.showMiniResult(for: ask)
            }
        }
        miniOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.closeMiniAsk() }
        }
        NSApplication.shared.setActivationPolicy(.regular)
        panel.makeKeyAndOrderFront(nil)
    }

    private func showMiniResult(for ask: MiniAIModel) {
        guard miniResultPanel == nil, let input = miniPanel else { return }
        let size = NSSize(width: 500, height: 310)
        let panel = makePanel(size: size)
        panel.contentView = NSHostingView(rootView: MiniAskResultView(
            model: ask, language: model?.language ?? .system,
            close: { [weak self] in self?.closeMiniAsk() },
            continueChat: { [weak self] in
                self?.closeMiniAsk()
                self?.showChatWindow(for: ask.chat)
            }
        ))
        let bounds = NSScreen.screens.first(where: { $0.frame.intersects(input.frame) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? input.frame
        let below = NSPoint(x: input.frame.minX, y: input.frame.minY - size.height - 8)
        let above = NSPoint(x: input.frame.minX, y: input.frame.maxY + 8)
        let proposed = below.y >= bounds.minY + 8 ? below : above
        panel.setFrameOrigin(visibleOrigin(proposed, size: size))
        miniResultPanel = panel
        panel.orderFrontRegardless()
    }

    private func closeMiniAsk() {
        if let miniOutsideClickMonitor { NSEvent.removeMonitor(miniOutsideClickMonitor) }
        miniOutsideClickMonitor = nil
        miniResultPanel?.orderOut(nil)
        miniResultPanel = nil
        miniPanel?.orderOut(nil)
        miniPanel = nil
        miniModel = nil
        miniReplyObserver = nil
        miniSourceContext = nil
        miniSourceValue = nil
        if chatWindow?.isVisible != true, quickOpenWindow?.isVisible != true {
            model?.chatDidClose()
        }
    }

    private func performDocumentAction(_ action: NotesDocumentAction) {
        guard let toolbarContext else { return }
        exporting = true
        toolbarPanel?.orderOut(nil)
        selectionPanel?.orderOut(nil)
        outlinePanel?.orderOut(nil)
        for window in NSApplication.shared.windows where window.isVisible {
            window.orderOut(nil)
        }
        model?.chatDidClose()
        Task { @MainActor in
            defer { exporting = false }
            do {
                guard let context = NotesContextMonitor().documentContext(for: toolbarContext) else {
                    throw NotesDocumentExportError.richTextUnavailable
                }
                let precomputedMarkdown: String?
                if (action == .copyMarkdown || action == .markdown), NotesSearchService.useNotesDatabase {
                    precomputedMarkdown = await enrichedDatabaseNote(matching: context.value)?.text
                } else {
                    precomputedMarkdown = nil
                }
                try await NotesDocumentActions.perform(
                    action,
                    context: context,
                    precomputedMarkdown: precomputedMarkdown
                )
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.tr("overlay.exportFailed", language: model?.language ?? .system)
                alert.informativeText = error is NotesDocumentExportError
                    ? L10n.tr("overlay.richTextUnavailable", language: model?.language ?? .system)
                    : error.localizedDescription
                alert.runModal()
            }
        }
    }

    private func enrichedDatabaseNote(
        matching rawText: String,
        title: String? = nil
    ) async -> NotesSearchItem? {
        let resolvedTitle: String
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedTitle = title
        } else {
            resolvedTitle = rawText.components(separatedBy: .newlines)
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        guard !resolvedTitle.isEmpty else { return nil }
        return try? await NotesSearchService.loadNote(matchingTitle: resolvedTitle, plainText: rawText)
    }

    func windowWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSWindow, closing === quickOpenWindow {
            quickOpenWindow = nil
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(10))
            self?.model?.chatDidClose()
        }
    }

    private func apply(_ action: SelectionPaletteAction, to context: EditingContext) {
        if context.isInTableCell || context.tableSelection != nil {
            guard !applyingSelectionFont,
                  NotesSelectionPalette.tableFormats.contains(action),
                  context.tableSelection == nil || action != .highlight,
                  case .editing(let current) = NotesContextMonitor().snapshot(),
                  sameSelection(current, context) else { return }
            invalidateSelectionFormats(clear: false)
            nextSelectionFormatRead = ProcessInfo.processInfo.systemUptime + 0.65
            applyingSelectionFont = true
            let pid = context.pid
            Task { @MainActor in
                defer { applyingSelectionFont = false }
                if action == .bold {
                    let sentMenu = await Task.detached(priority: .userInitiated) {
                        NotesHighlightAction.applyToTableSelection(.bold, pid: pid)
                    }.value
                    if sentMenu {
                        model?.recordSelectionFormattingResult("bold: native command sent")
                    } else if let events = action.selectionKeyEvents(source: CGEventSource(stateID: .hidSystemState)) {
                        events.down.postToPid(pid)
                        events.up.postToPid(pid)
                        model?.recordSelectionFormattingResult("bold: shortcut fallback sent")
                    } else {
                        model?.recordSelectionFormattingResult("bold: Notes menu command unavailable for this selection")
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                    return
                }
                guard let style = NotesHighlightAction.Style(rawValue: action.rawValue) else { return }
                let sent = await Task.detached(priority: .userInitiated) {
                    NotesHighlightAction.applyToTableSelection(style, pid: pid)
                }.value
                model?.recordSelectionFormattingResult(sent
                    ? "\(style.rawValue): native command sent"
                    : "\(style.rawValue): Notes menu command unavailable for this selection")
                try? await Task.sleep(for: .milliseconds(200))
            }
            return
        }
        selectionPanel?.orderOut(nil)
        invalidateSelectionFormats(clear: false)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == context.pid else {
            if action == .italic { model?.recordSelectionFormattingResult("italic: Notes is no longer active") }
            return
        }
        if action.selectionShortcut == nil, let style = NotesHighlightAction.Style(rawValue: action.rawValue) {
            guard !applyingSelectionFont else { return }
            applyingSelectionFont = true
            Task {
                defer { applyingSelectionFont = false }
                let report: NotesHighlightAction.Report
                if !context.isInTableCell, style == .italic, let ranges = partialItalicRanges(in: context) {
                    report = await clearPartialItalic(ranges, in: context)
                } else {
                    report = await NotesHighlightAction.perform(
                        style, to: context.element, pid: context.pid,
                        range: context.selectedRange, selectedText: context.selectedText,
                        preserveTableFocus: context.isInTableCell
                    )
                }
                model?.recordSelectionFormattingResult(report.detail)
            }
            return
        }
        guard AXHelpers.attribute(kAXValueAttribute, of: context.element) as? String == context.value else { return }
        if selectedRange(in: context) != context.selectedRange {
            guard !context.isInTableCell else { return }
            _ = AXUIElementSetAttributeValue(context.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard AXHelpers.setSelectedRange(context.selectedRange, in: context.element),
                  selectedRange(in: context) == context.selectedRange else { return }
        }
        guard let events = action.selectionKeyEvents(source: CGEventSource(stateID: .hidSystemState)) else { return }
        events.down.postToPid(context.pid)
        events.up.postToPid(context.pid)
    }

    private func selectedRange(in context: EditingContext) -> NSRange? {
        AXHelpers.selectedRange(of: context.element)
    }

    private func partialItalicRanges(in context: EditingContext) -> [NSRange]? {
        _ = AXUIElementSetMessagingTimeout(context.element, 0.08)
        defer { _ = AXUIElementSetMessagingTimeout(context.element, 0) }
        let text = AXHelpers.attributedString(for: context.selectedRange, in: context.element)
        return SelectionItalicStyle.partialRanges(
            selection: context.selectedRange, selectedText: context.selectedText, richText: text
        )
    }

    private func clearPartialItalic(_ ranges: [NSRange], in context: EditingContext)
        async -> NotesHighlightAction.Report {
        var current = context.selectedRange
        func selectionIsCurrent() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == context.pid &&
                AXHelpers.attribute(kAXValueAttribute, of: context.element) as? String == context.value &&
                selectedRange(in: context) == current
        }
        defer {
            if selectionIsCurrent() { _ = AXHelpers.setSelectedRange(context.selectedRange, in: context.element) }
        }
        for range in ranges {
            guard selectionIsCurrent() else {
                return .init(applied: false, detail: "italic: selection changed during removal")
            }
            current = range
            let report = await NotesHighlightAction.perform(
                .italic, to: context.element, pid: context.pid, range: range,
                selectedText: (context.value as NSString).substring(with: range)
            )
            if !report.applied { return report }
        }
        return .init(applied: true, detail: "italic: cleared the italic runs through the native menu")
    }

    private func makePanel(size: NSSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private func cocoaRect(_ axRect: CGRect) -> CGRect {
        let primaryTop = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.maxY
            ?? NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: axRect.minX, y: primaryTop - axRect.maxY,
                      width: axRect.width, height: axRect.height)
    }

    private func visibleOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let point = NSPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        let visible = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? .zero
        return NSPoint(x: min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8),
                       y: min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8))
    }

    private func boundedOrigin(_ origin: NSPoint, size: NSSize, bounds: NSRect) -> NSPoint {
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(bounds) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? bounds
        let visible = bounds.intersection(screen)
        guard !visible.isNull, visible.width >= size.width + 16,
              visible.height >= size.height + 16 else {
            return visibleOrigin(origin, size: size)
        }
        return NSPoint(x: min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8),
                       y: min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8))
    }
}

private final class MiniAskPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
private final class NotesSelectionFormats: ObservableObject {
    @Published var states: [SelectionPaletteAction: SelectionFormatState] = [:]
}

private struct FloatingPanelButtonStyle: ButtonStyle {
    var background: Color = .clear
    var formatState: SelectionFormatState?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(FloatingPanelButtonFeedback(
            background: background, isPressed: configuration.isPressed, formatState: formatState
        ))
    }
}

private struct FloatingPanelButtonFeedback: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    let background: Color
    let isPressed: Bool
    var formatState: SelectionFormatState?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        content
            .background {
                shape.fill(background)
                    .overlay { shape.fill(Color.primary.opacity(isPressed ? 0.18 : isHovered ? 0.09 : 0)) }
                    .overlay {
                        if let formatState {
                            shape.strokeBorder(Color.accentColor.opacity(0.65),
                                               style: StrokeStyle(lineWidth: 1, dash: formatState == .mixed ? [2, 2] : []))
                        }
                    }
            }
            .background { FloatingPanelHoverTracking { isHovered = $0 } }
            .scaleEffect(reduceMotion ? 1 : isPressed ? 0.94 : 1)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
            .animation(reduceMotion || isPressed ? nil : .easeOut(duration: 0.12), value: isPressed)
    }
}

private struct FloatingPanelHoverTracking: NSViewRepresentable {
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onHover = onHover
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onHover = onHover
    }

    final class TrackingView: NSView {
        var onHover: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas { removeTrackingArea(area) }
            // The floating panel can receive hover while Notes remains the active app.
            addTrackingArea(NSTrackingArea(rect: .zero, options: [
                .mouseEnteredAndExited, .activeAlways, .inVisibleRect
            ], owner: self, userInfo: nil))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }
}

private struct NotesCornerToolbar: View {
    let language: AppLanguage
    let outline: () -> Void
    let ai: () -> Void
    let documentAction: (NotesDocumentAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: outline) {
                Image(systemName: "list.bullet.indent")
                    .frame(width: 40, height: 32)
            }
            .buttonStyle(FloatingPanelButtonStyle())
            .help(tr("overlay.outline"))
            .accessibilityLabel(tr("overlay.outline"))
            Button(action: ai) {
                Image(systemName: "sparkles")
                    .frame(width: 40, height: 32)
            }
            .buttonStyle(FloatingPanelButtonStyle())
            .help("AI")
            .accessibilityLabel("AI")
            Menu {
                Button(tr("overlay.copy")) { documentAction(.copy) }
                Button(tr("overlay.copyMarkdown")) { documentAction(.copyMarkdown) }
                Divider()
                Button(tr("overlay.exportText")) { documentAction(.text) }
                Button(tr("overlay.exportMarkdown")) { documentAction(.markdown) }
                Button(tr("overlay.exportPDF")) { documentAction(.pdf) }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 32, height: 32)
                    .modifier(FloatingPanelButtonFeedback(background: .clear, isPressed: false))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help(tr("overlay.more"))
            .accessibilityLabel(tr("overlay.more"))
        }
        .font(.system(size: 17, weight: .regular))
        .foregroundStyle(Color.primary.opacity(0.65))
        .padding(5)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07)))
        .shadow(color: .black.opacity(0.08), radius: 9, y: 3)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}

private struct NotesSelectionPalette: View {
    @ObservedObject private var configuration = SelectionPaletteConfiguration.shared
    @ObservedObject var formats: NotesSelectionFormats
    let isInTableCell: Bool
    let isTableBlock: Bool
    let language: AppLanguage
    let format: (SelectionPaletteAction) -> Void
    let ai: (SelectionPaletteAction) -> Void

    static let tableFormats: [SelectionPaletteAction] = [.bold, .italic, .underline, .strikethrough, .highlight]

    var body: some View {
        let rows = configuration.rows
        VStack(spacing: SelectionPaletteLayout.spacing) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                HStack(spacing: SelectionPaletteLayout.spacing) {
                    ForEach(row) { item in
                        actionButton(item, width: SelectionPaletteLayout.width(
                            for: item, in: row, rows: rows
                        ))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: SelectionPaletteLayout.buttonHeight,
                       alignment: .leading)
            }
        }
        .padding(SelectionPaletteLayout.padding)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    }

    private func actionButton(_ item: SelectionPaletteAction, width: CGFloat) -> some View {
        let isDisabled = (isInTableCell && item.isFormat && !Self.tableFormats.contains(item)) ||
            (isTableBlock && (!item.isFormat || item == .highlight))
        let state = isDisabled ? nil : formats.states[item]
        let background = switch state {
        case .active: Color.accentColor.opacity(0.24)
        case .mixed: Color.accentColor.opacity(0.10)
        case nil: item == .ask ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)
        }
        return Button {
            if item.isFormat { format(item) } else { ai(item) }
        } label: {
            Group {
                if !item.isFormat {
                    Text(tr(item.titleKey))
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else if let short = item.shortLabel {
                    Text(short).font(.system(size: 13, weight: .semibold))
                } else {
                    Image(systemName: item.symbol)
                        .font(.system(size: 14, weight: .medium))
                }
            }
                .frame(width: width,
                       height: SelectionPaletteLayout.buttonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(FloatingPanelButtonStyle(background: background, formatState: state))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .help(tr(item.titleKey))
        .accessibilityLabel(tr(item.titleKey))
        .accessibilityAddTraits(state == .active ? .isSelected : [])
        .accessibilityValue(state == .mixed ? tr("overlay.formatMixed") : "")
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}

private struct SelectionAIResultView: View {
    @ObservedObject var chat: AIChatModel
    let action: SelectionPaletteAction
    let language: AppLanguage
    let width: CGFloat
    let close: () -> Void
    let continueChat: () -> Void

    private var reply: String {
        chat.messages.last(where: { $0.role == "assistant" })?.text ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: action.symbol)
                    .foregroundStyle(Color.accentColor)
                Text(tr(action.titleKey))
                    .font(.system(size: 14, weight: .semibold))
                if chat.isSending { ProgressView().controlSize(.small) }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(FloatingPanelButtonStyle())
                .foregroundStyle(.secondary)
            }
            Divider()
            ScrollView {
                if !reply.isEmpty {
                    MarkdownMessageView(source: reply)
                        .padding(.vertical, 3)
                } else if let error = chat.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(tr("ai.selection.waiting"))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !reply.isEmpty, let error = chat.errorMessage {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
                    .lineLimit(2)
            }
            HStack {
                Spacer()
                Button(tr("ai.selection.continue"), action: continueChat)
                    .buttonStyle(.bordered)
                    .disabled(chat.messages.isEmpty)
            }
        }
        .padding(15)
        .frame(width: width, height: 330)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}

private struct MiniAskResultView: View {
    @ObservedObject var model: MiniAIModel
    let language: AppLanguage
    let close: () -> Void
    let continueChat: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                Text(tr("miniAsk.result"))
                    .font(.system(size: 14, weight: .semibold))
                if model.isSending { ProgressView().controlSize(.small) }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            Divider()
            ScrollView {
                if !model.response.isEmpty {
                    MarkdownMessageView(source: model.response)
                        .padding(.vertical, 3)
                } else if let error = model.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(tr("ai.selection.waiting"))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.response.isEmpty, let error = model.errorMessage {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
                    .lineLimit(2)
            }
            HStack {
                Spacer()
                Button(tr("ai.selection.continue"), action: continueChat)
                    .buttonStyle(.bordered)
                    .disabled(!model.hasSubmitted)
            }
        }
        .padding(15)
        .frame(width: 500, height: 310)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}

private struct NotesOutlinePanel: View {
    let entries: [NotesOutlineEntry]
    let language: AppLanguage
    let select: (NotesOutlineEntry) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("overlay.outline"))
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            if entries.isEmpty {
                Text(tr("overlay.outline.empty"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            Button { select(entry) } label: {
                                HStack(spacing: 0) {
                                    Text(entry.title)
                                        .lineLimit(1)
                                        .font(.system(size: 13, weight: entry.level == 1
                                                      ? .semibold : .regular))
                                        .padding(.leading, CGFloat(entry.level - 1) * 14)
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                            .background(Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 300, height: 330)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20)
            .strokeBorder(Color.primary.opacity(0.09)))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 7)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}
