import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var permissionGranted = false
    @Published private(set) var accessibilityAccessDenied = false
    @Published private(set) var appBundleMissing = false
    @Published private(set) var useNotesDatabase = UserDefaults.standard.bool(forKey: "useNotesDatabase")
    @Published private(set) var notesDatabaseAccessGranted = false
    @Published private(set) var notesActive = false
    @Published private(set) var context: EditingContext?
    @Published private(set) var lastContext: EditingContext?
    @Published private(set) var markdownEnabled = UserDefaults.standard.object(forKey: "markdownEnabled") as? Bool ?? true
    @Published private(set) var language = AppLanguage(
        rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
    ) ?? .system
    @Published private(set) var theme = AppTheme(
        rawValue: UserDefaults.standard.string(forKey: "appTheme") ?? "auto"
    ) ?? .auto
    @Published private(set) var silentLaunch = UserDefaults.standard.bool(forKey: "silentLaunch")
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemNeedsApproval = false
    @Published private(set) var loginItemError: String?
    @Published private(set) var debugEnabled = UserDefaults.standard.bool(forKey: "debugEnabled")
    @Published private(set) var disabledCommands = Set(
        (UserDefaults.standard.stringArray(forKey: "disabledCommands") ?? [])
            .compactMap(FormattingCommand.init(rawValue:))
    )
    @Published private(set) var disabledDividerMarkers = Set(
        UserDefaults.standard.stringArray(forKey: "disabledDividerMarkers") ?? []
    )
    @Published private(set) var disabledInlineStyles = Set(
        (UserDefaults.standard.stringArray(forKey: "disabledInlineStyles") ?? [])
            .compactMap(InlineStyle.init(rawValue:))
    )
    @Published private(set) var lastAction = "Waiting for a Markdown trigger"
    @Published var settingsTab: AppSettingsTab = .general
    @Published var showUpdateSheet = false

    private let monitor = NotesContextMonitor()
    private var triggerEngine = MarkdownTriggerEngine()
    private var inlineEngine = InlineMarkdownEngine()
    private var slashEngine = SlashCommandEngine()
    private var processing = false
    private var timer: Timer?
    private var refreshCount = 0
    private var lastDebugLine = ""
    private var settingsWindow: NSWindow?
    private let settingsWindowDelegate = SettingsWindowDelegate()
    private var overlay: NotesOverlayCoordinator?
    private var quickOpenGlobalMonitor: Any?
    private var quickOpenLocalMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []

    private init() {
        guard SingleInstanceGuard.shared.isPrimary else { return }
        refreshLoginItem()
        refreshNotesDatabaseAccess()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 0.005
    }

    func handleLaunch() {
        applyTheme()
        refreshNotesDatabaseAccess()
        overlay = NotesOverlayCoordinator(model: self)
        installQuickOpenShortcut()
        installWorkspaceObservers()
        refresh()
        if !silentLaunch { showSettings(activate: false) }
        Task { await UpdateService.shared.checkForUpdates() }
    }

    private func installWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let terminate = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.Notes" else { return }
            Task { @MainActor [weak self] in
                self?.handleNotesTerminated()
            }
        }
        let launch = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.Notes" else { return }
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        let activate = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.Notes" else { return }
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        workspaceObservers = [terminate, launch, activate]
    }

    private func handleNotesTerminated() {
        overlay?.handleNotesTerminated()
        if notesActive { notesActive = false }
        if context != nil { context = nil }
        if accessibilityAccessDenied { accessibilityAccessDenied = false }
        if appBundleMissing { appBundleMissing = false }
        triggerEngine.reset()
        inlineEngine.reset()
        slashEngine.reset()
    }

    func showUpdatePage() {
        showSettings(tab: .about)
        showUpdateSheet = true
    }

    private func installQuickOpenShortcut() {
        quickOpenGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            guard Self.isQuickOpenShortcut(event) else { return }
            Task { @MainActor in self?.overlay?.showQuickOpen() }
        }
        quickOpenLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            guard Self.isQuickOpenShortcut(event) else { return event }
            Task { @MainActor in self?.overlay?.showQuickOpen() }
            return nil
        }
    }

    private nonisolated static func isQuickOpenShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(
            [.command, .shift, .option, .control]
        )
        return event.keyCode == 31 && modifiers == [.command, .shift]
    }

    func showSettings(activate: Bool = true, tab: AppSettingsTab? = nil) {
        if let tab { settingsTab = tab }
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = NSHostingController(rootView: SettingsView(model: self))
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            settingsWindowDelegate.model = self
            window.delegate = settingsWindowDelegate
            window.center()
            settingsWindow = window
        }
        settingsWindow?.title = L10n.tr("window.settings", language: language)
        NSApplication.shared.setActivationPolicy(.regular)
        if activate {
            settingsWindow?.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            settingsWindow?.orderFrontRegardless()
        }
    }

    func settingsDidClose() {
        if overlay?.chatIsVisible != true {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
        UserDefaults.standard.set(newLanguage.rawValue, forKey: "appLanguage")
        settingsWindow?.title = L10n.tr("window.settings", language: language)
    }

    func setTheme(_ newTheme: AppTheme) {
        theme = newTheme
        UserDefaults.standard.set(newTheme.rawValue, forKey: "appTheme")
        applyTheme()
    }

    func applyTheme() {
        NSApplication.shared.appearance = theme.nsAppearance
    }

    func setSilentLaunch(_ enabled: Bool) {
        silentLaunch = enabled
        UserDefaults.standard.set(enabled, forKey: "silentLaunch")
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginItemError = error.localizedDescription
        }
        refreshLoginItem()
    }

    private func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        let isRegistered = status == .enabled || status == .requiresApproval
        let needsApproval = status == .requiresApproval
        if launchAtLogin != isRegistered { launchAtLogin = isRegistered }
        if loginItemNeedsApproval != needsApproval { loginItemNeedsApproval = needsApproval }
    }

    func requestPermission() {
        AccessibilityPermission.request()
        refresh()
    }

    func setUseNotesDatabase(_ enabled: Bool) {
        useNotesDatabase = enabled
        UserDefaults.standard.set(enabled, forKey: "useNotesDatabase")
        notesDatabaseAccessGranted = NotesDatabaseReader.canAccessDatabase()
        NotesLibraryModel.shared.load(force: true)
    }

    func refreshNotesDatabaseAccess() {
        let granted = NotesDatabaseReader.canAccessDatabase()
        let becameGranted = granted && !notesDatabaseAccessGranted
        if notesDatabaseAccessGranted != granted {
            notesDatabaseAccessGranted = granted
        }
        if becameGranted && useNotesDatabase {
            NotesLibraryModel.shared.load(force: true)
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggleMarkdown() {
        markdownEnabled.toggle()
        UserDefaults.standard.set(markdownEnabled, forKey: "markdownEnabled")
        triggerEngine.reset()
        inlineEngine.reset()
    }

    func toggleDebug() {
        debugEnabled.toggle()
        UserDefaults.standard.set(debugEnabled, forKey: "debugEnabled")
        if !debugEnabled { lastContext = nil }
    }

    func isEnabled(_ trigger: MarkdownTrigger) -> Bool {
        trigger.command == .divider
            ? !disabledDividerMarkers.contains(trigger.literal)
            : !disabledCommands.contains(trigger.command)
    }

    func setEnabled(_ trigger: MarkdownTrigger, enabled: Bool) {
        if trigger.command == .divider {
            if enabled {
                disabledDividerMarkers.remove(trigger.literal)
            } else {
                disabledDividerMarkers.insert(trigger.literal)
            }
            UserDefaults.standard.set(disabledDividerMarkers.sorted(),
                                      forKey: "disabledDividerMarkers")
        } else {
            if enabled {
                disabledCommands.remove(trigger.command)
            } else {
                disabledCommands.insert(trigger.command)
            }
            UserDefaults.standard.set(disabledCommands.map(\.rawValue).sorted(),
                                      forKey: "disabledCommands")
        }
        triggerEngine.reset()
    }

    func isEnabled(_ style: InlineStyle) -> Bool {
        !disabledInlineStyles.contains(style)
    }

    func setEnabled(_ style: InlineStyle, enabled: Bool) {
        if enabled {
            disabledInlineStyles.remove(style)
        } else {
            disabledInlineStyles.insert(style)
        }
        UserDefaults.standard.set(disabledInlineStyles.map(\.rawValue).sorted(),
                                  forKey: "disabledInlineStyles")
        inlineEngine.reset()
    }

    func refresh() {
        refreshCount += 1
        if refreshCount >= 25 {
            refreshCount = 0
            refreshLoginItem()
            refreshNotesDatabaseAccess()
        }
        let granted = AccessibilityPermission.isGranted
        if permissionGranted != granted { permissionGranted = granted }
        guard permissionGranted else {
            overlay?.hideFloatingPanels()
            if accessibilityAccessDenied { accessibilityAccessDenied = false }
            if appBundleMissing { appBundleMissing = false }
            if notesActive { notesActive = false }
            if context != nil { context = nil }
            triggerEngine.reset()
            inlineEngine.reset()
            slashEngine.reset()
            return
        }

        // Menu commands own the Notes selection briefly. Don't compete with
        // their bounded worker by polling the same AX tree on the UI thread.
        guard !processing, overlay?.isApplyingSelectionFormat != true else { return }
        switch monitor.snapshot() {
        case .inactive:
            overlay?.hideFloatingPanels()
            if notesActive { notesActive = false }
            if context != nil { context = nil }
            triggerEngine.reset()
            inlineEngine.reset()
            slashEngine.reset()
        case .notEditing:
            overlay?.hideFloatingPanels()
            if accessibilityAccessDenied { accessibilityAccessDenied = false }
            if appBundleMissing { appBundleMissing = false }
            if !notesActive { notesActive = true }
            if context != nil { context = nil }
            triggerEngine.reset()
            inlineEngine.reset()
            slashEngine.reset()
        case .accessibilityDenied:
            overlay?.hideFloatingPanels()
            if !notesActive { notesActive = true }
            if context != nil { context = nil }
            triggerEngine.reset()
            inlineEngine.reset()
            slashEngine.reset()
            let missing = Bundle.main.executablePath.map { !FileManager.default.fileExists(atPath: $0) } ?? false
            if !accessibilityAccessDenied { accessibilityAccessDenied = true }
            if appBundleMissing != missing { appBundleMissing = missing }
            lastAction = missing
                ? "Accessibility rejected by Notes: running NoteMark.app was moved or replaced. Quit and reopen NoteMark."
                : "Accessibility rejected by Notes (AXError.apiDisabled). Re-enable NoteMark in Accessibility settings and relaunch."
        case .editing(let snapshot):
            overlay?.update(context: snapshot)
            if accessibilityAccessDenied { accessibilityAccessDenied = false }
            if appBundleMissing { appBundleMissing = false }
            if !notesActive { notesActive = true }
            if context?.pid != snapshot.pid ||
               context?.value != snapshot.value ||
               context?.selectedRange != snapshot.selectedRange ||
               context?.windowRect != snapshot.windowRect ||
               context?.selectionRect != snapshot.selectionRect {
                context = snapshot
                if debugEnabled { lastContext = snapshot }
            }
            if snapshot.isInTableCell || snapshot.tableSelection != nil {
                triggerEngine.reset()
                inlineEngine.reset()
                slashEngine.reset()
                return
            }
            let enabledCommands = Set(FormattingCommand.allCases).subtracting(disabledCommands)
            let enabledDividerMarkers = Set(
                MarkdownTrigger.all.filter { $0.command == .divider }.map(\.literal)
            ).subtracting(disabledDividerMarkers)
            let enabledInlineStyles = Set(InlineStyle.allCases).subtracting(disabledInlineStyles)
            if !processing, let slash = slashEngine.observe(snapshot) {
                processing = true
                Task { @MainActor in
                    let updated = await SlashCommandExecutor().remove(slash, from: snapshot)
                    processing = false
                    if let updated {
                        switch slash {
                        case .ask:
                            overlay?.showMiniAsk(context: snapshot, noteText: updated)
                        case .search:
                            overlay?.showQuickOpen()
                        case .outline:
                            if case .editing(let current) = monitor.snapshot() {
                                overlay?.showOutlineFromSlash(context: current)
                            }
                        case .ai:
                            if case .editing(let current) = monitor.snapshot() {
                                overlay?.showChat(selection: nil, instruction: nil,
                                                  context: current)
                            }
                        }
                        lastAction = "Opened \(slash.rawValue)"
                    } else {
                        lastAction = "Could not remove \(slash.rawValue)"
                    }
                }
            } else if markdownEnabled && !processing {
                let paragraph = triggerEngine.observe(
                    snapshot,
                    enabledCommands: enabledCommands,
                    enabledDividerMarkers: enabledDividerMarkers
                )
                let inline = inlineEngine.observe(snapshot, enabledStyles: enabledInlineStyles)
                if let paragraph {
                    processing = true
                    lastAction = "Converting \(paragraph.literal.debugDescription) to \(paragraph.command.label)…"
                    Task { @MainActor in
                        let result = await FormattingCommandExecutor(monitor: monitor)
                            .perform(paragraph, from: snapshot)
                        lastAction = result
                        processing = false
                        triggerEngine.suppress(snapshot, trigger: paragraph)
                    }
                } else if let inline {
                    processing = true
                    lastAction = "Converting \(inline.style.example)…"
                    Task { @MainActor in
                        let result = await InlineFormattingExecutor(monitor: monitor)
                            .perform(inline, from: snapshot)
                        lastAction = result
                        processing = false
                        inlineEngine.suppress(snapshot, trigger: inline)
                    }
                }
            }
#if DEBUG
            if debugEnabled {
                let line = "value=\(snapshot.value.debugDescription) range=\(snapshot.selectedRange) " +
                    "selected=\(snapshot.selectedText.debugDescription) caret=\(String(describing: snapshot.selectionRect))"
                if line != lastDebugLine {
                    print("[NoteMark] Apple Notes editable=true \(line)")
                    lastDebugLine = line
                }
            }
#endif
        }
    }

    func openAIChat(selection: String? = nil, instruction: String? = nil) {
        overlay?.showChat(selection: selection, instruction: instruction)
    }

    func recordSelectionFormattingResult(_ detail: String) {
        lastAction = detail
        NSLog("[NoteMark] Selection format: %@", detail)
    }

    func chatDidClose() {
        if settingsWindow?.isVisible != true && overlay?.chatIsVisible != true {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }
}

@MainActor
private final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    weak var model: AppModel?

    func windowWillClose(_ notification: Notification) {
        model?.settingsDidClose()
    }
}
