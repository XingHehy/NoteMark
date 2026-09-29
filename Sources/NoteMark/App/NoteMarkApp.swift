import AppKit
import SwiftUI

@main
struct NoteMarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var updates = UpdateService.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .renderingMode(.template)
                .frame(width: 20, height: 20)
                .overlay(alignment: .topTrailing) {
                    if updates.availableRelease != nil {
                        Circle()
                            .fill(.red)
                            .frame(width: 6, height: 6)
                            .offset(x: 1, y: 1)
                    }
                }
        }
        .menuBarExtraStyle(.menu)
    }
}
