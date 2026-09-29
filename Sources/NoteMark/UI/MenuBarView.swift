import AppKit
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var updates = UpdateService.shared

    var body: some View {
        Button(L10n.tr(model.markdownEnabled ? "menu.disable" : "menu.enable",
                       language: model.language)) {
            model.toggleMarkdown()
        }

        Button(L10n.tr("menu.settings", language: model.language)) { model.showSettings() }

        if let release = updates.availableRelease {
            Button {
                model.showUpdatePage()
            } label: {
                Label(String(format: L10n.tr("menu.updateAvailable", language: model.language),
                             release.version), systemImage: "circle.fill")
            }
        }

        Divider()

        Button(L10n.tr("menu.quit", language: model.language)) {
            NSApplication.shared.terminate(nil)
        }
    }
}
