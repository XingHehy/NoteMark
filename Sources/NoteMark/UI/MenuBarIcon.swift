import AppKit

enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let page = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 1, width: 13, height: 16),
                                    xRadius: 2, yRadius: 2)
            page.lineWidth = 1.3
            page.stroke()

            let details = NSBezierPath()
            details.lineWidth = 1.3
            details.lineCapStyle = .round
            details.move(to: NSPoint(x: 3.5, y: 12.5))
            details.line(to: NSPoint(x: 14.5, y: 12.5))
            details.move(to: NSPoint(x: 5, y: 9.5))
            details.line(to: NSPoint(x: 8, y: 9.5))
            details.move(to: NSPoint(x: 5, y: 6.5))
            details.line(to: NSPoint(x: 7.5, y: 6.5))
            details.stroke()

            let hash = NSBezierPath()
            hash.lineWidth = 1.3
            hash.lineCapStyle = .round
            hash.move(to: NSPoint(x: 10.5, y: 4))
            hash.line(to: NSPoint(x: 11.4, y: 9.5))
            hash.move(to: NSPoint(x: 13, y: 4))
            hash.line(to: NSPoint(x: 13.9, y: 9.5))
            hash.move(to: NSPoint(x: 9.9, y: 6))
            hash.line(to: NSPoint(x: 14.2, y: 6))
            hash.move(to: NSPoint(x: 10.2, y: 8))
            hash.line(to: NSPoint(x: 14.5, y: 8))
            hash.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
