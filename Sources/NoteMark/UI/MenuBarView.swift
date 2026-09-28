import AppKit
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle(L10n.tr("menu.enable", language: model.language), isOn: Binding(
            get: { model.markdownEnabled },
            set: { _ in model.toggleMarkdown() }
        ))

        Button(L10n.tr("menu.settings", language: model.language)) { model.showSettings() }

        Divider()

        Button(L10n.tr("menu.quit", language: model.language)) {
            NSApplication.shared.terminate(nil)
        }
    }
}
