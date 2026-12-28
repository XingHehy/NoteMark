import AppKit

@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        guard let url = Bundle.main.url(forResource: "NoteMark-menu", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(systemSymbolName: "note.text", accessibilityDescription: "NoteMark")
                ?? NSImage(size: NSSize(width: 18, height: 18))
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()
}
