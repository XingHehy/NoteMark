import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var permissionGranted = false
    @Published private(set) var notesActive = false
    @Published private(set) var context: EditingContext?
    @Published private(set) var lastContext: EditingContext?
    @Published private(set) var markdownEnabled = UserDefaults.standard.object(forKey: "markdownEnabled") as? Bool ?? true
    @Published private(set) var language = AppLanguage(
        rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
    ) ?? .system
    @Published private(set) var silentLaunch = UserDefaults.standard.bool(forKey: "silentLaunch")
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemNeedsApproval = false
    @Published private(set) var loginItemError: String?
    @Published private(set) var debugEnabled = UserDefaults.standard.bool(forKey: "debugEnabled")
    @Published private(set) var disabledCommands = Set(
        (UserDefaults.standard.stringArray(forKey: "disabledCommands") ?? [])
            .compactMap(FormattingCommand.init(rawValue:))
    )
    @Published private(set) var lastAction = "Waiting for a Markdown trigger"

    private let monitor = NotesContextMonitor()
    private var triggerEngine = MarkdownTriggerEngine()
    private var processing = false
    private var timer: Timer?
    private var refreshCount = 0
    private var lastDebugLine = ""
    private var settingsWindow: NSWindow?
    private let settingsWindowDelegate = SettingsWindowDelegate()

    private init() {
        refreshLoginItem()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 0.005
    }

    func handleLaunch() {
        if !silentLaunch { showSettings(activate: false) }
    }

    func showSettings(activate: Bool = true) {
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
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
        UserDefaults.standard.set(newLanguage.rawValue, forKey: "appLanguage")
        settingsWindow?.title = L10n.tr("window.settings", language: language)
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

    func toggleMarkdown() {
        markdownEnabled.toggle()
        UserDefaults.standard.set(markdownEnabled, forKey: "markdownEnabled")
        triggerEngine.reset()
    }

    func toggleDebug() {
        debugEnabled.toggle()
        UserDefaults.standard.set(debugEnabled, forKey: "debugEnabled")
        if !debugEnabled { lastContext = nil }
    }

    func isEnabled(_ command: FormattingCommand) -> Bool {
        !disabledCommands.contains(command)
    }

    func setEnabled(_ command: FormattingCommand, enabled: Bool) {
        if enabled {
            disabledCommands.remove(command)
        } else {
            disabledCommands.insert(command)
        }
        UserDefaults.standard.set(disabledCommands.map(\.rawValue).sorted(), forKey: "disabledCommands")
        triggerEngine.reset()
    }

    func refresh() {
        refreshCount += 1
        if refreshCount >= 25 {
            refreshCount = 0
            refreshLoginItem()
        }
        let granted = AccessibilityPermission.isGranted
        if permissionGranted != granted { permissionGranted = granted }
        guard permissionGranted else {
            if notesActive { notesActive = false }
            if context != nil { context = nil }
            triggerEngine.reset()
            return
        }

        switch monitor.snapshot() {
        case .inactive:
            if notesActive { notesActive = false }
            if context != nil { context = nil }
            triggerEngine.reset()
        case .notEditing:
            if !notesActive { notesActive = true }
            if context != nil { context = nil }
            triggerEngine.reset()
        case .editing(let snapshot):
            if !notesActive { notesActive = true }
            if context?.pid != snapshot.pid ||
               context?.value != snapshot.value ||
               context?.selectedRange != snapshot.selectedRange ||
               context?.selectionRect != snapshot.selectionRect {
                context = snapshot
                if debugEnabled { lastContext = snapshot }
            }
            let enabledCommands = Set(FormattingCommand.allCases).subtracting(disabledCommands)
            if markdownEnabled && !processing,
               let trigger = triggerEngine.observe(snapshot, enabledCommands: enabledCommands) {
                processing = true
                lastAction = "Converting \(trigger.literal.debugDescription) to \(trigger.command.label)…"
                Task { @MainActor in
                    let result = await FormattingCommandExecutor(monitor: monitor).perform(trigger, from: snapshot)
                    lastAction = result
                    processing = false
                    triggerEngine.suppress(snapshot, trigger: trigger)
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
}

@MainActor
private final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    weak var model: AppModel?

    func windowWillClose(_ notification: Notification) {
        model?.settingsDidClose()
    }
}
