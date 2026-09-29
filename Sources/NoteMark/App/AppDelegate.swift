import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard SingleInstanceGuard.shared.isPrimary else {
            showStartupAlert(for: SingleInstanceGuard.shared.status)
            NSApplication.shared.terminate(nil)
            return
        }
        if let iconURL = Bundle.main.url(forResource: "NoteMark", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = icon
        }
        AppModel.shared.handleLaunch()
    }

    private func showStartupAlert(for status: SingleInstanceGuard.Status) {
        let language = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "system")
            ?? .system
        let alert = NSAlert()
        alert.alertStyle = status == .alreadyRunning ? .informational : .warning
        if status == .alreadyRunning {
            alert.messageText = L10n.tr("startup.duplicate.title", language: language)
            alert.informativeText = L10n.tr("startup.duplicate.message", language: language)
        } else {
            alert.messageText = L10n.tr("startup.lockError.title", language: language)
            alert.informativeText = L10n.tr("startup.lockError.message", language: language)
        }
        alert.addButton(withTitle: L10n.tr("startup.ok", language: language))
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
