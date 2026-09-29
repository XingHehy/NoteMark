import AppKit

@MainActor
enum AIKeychainNotice {
    private static var explainedThisLaunch = false

    static func confirm(language: AppLanguage) -> Bool {
        if explainedThisLaunch { return true }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.tr("ai.keychainNotice.title", language: language)
        alert.informativeText = L10n.tr("ai.keychainNotice.message", language: language)
        alert.addButton(withTitle: L10n.tr("ai.keychainNotice.continue", language: language))
        alert.addButton(withTitle: L10n.tr("ai.keychainNotice.later", language: language))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        explainedThisLaunch = true
        return true
    }
}
