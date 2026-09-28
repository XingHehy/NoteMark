import AppKit
import SwiftUI

@main
struct NoteMarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .renderingMode(.template)
        }
        .menuBarExtraStyle(.menu)
    }
}
