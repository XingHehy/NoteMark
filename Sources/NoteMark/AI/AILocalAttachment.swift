import AppKit
import Foundation
import PDFKit

struct AILocalFileAttachment: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let text: String

    init(url: URL) throws {
        self.url = url
        name = url.lastPathComponent
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 10_000_000 else { throw AttachmentError.tooLarge }
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let document = PDFDocument(data: data) else { throw AttachmentError.unreadable }
            text = (0..<min(document.pageCount, 200))
                .compactMap { document.page(at: $0)?.string }.joined(separator: "\n\n")
        case "rtf", "rtfd":
            text = try NSAttributedString(data: data, options: [:],
                                          documentAttributes: nil).string
        default:
            guard let decoded = String(data: data, encoding: .utf8),
                  !decoded.contains("\0") else { throw AttachmentError.unreadable }
            text = decoded
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AttachmentError.empty
        }
        if text.count > 100_000 { throw AttachmentError.tooLarge }
    }
}

struct AIImageAttachment: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let dataURL: String
    let thumbnailDataURL: String

    init(url: URL) throws {
        self.url = url
        name = url.lastPathComponent
        guard let source = NSImage(contentsOf: url),
              source.size.width > 0, source.size.height > 0 else {
            throw AttachmentError.unreadable
        }
        let jpeg = try Self.jpegData(source, maxDimension: 1600, quality: 0.78)
        guard jpeg.count <= 5_000_000 else { throw AttachmentError.tooLarge }
        dataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        let thumbnail = try Self.jpegData(source, maxDimension: 120, quality: 0.65)
        thumbnailDataURL = "data:image/jpeg;base64," + thumbnail.base64EncodedString()
    }

    private static func jpegData(_ source: NSImage, maxDimension: CGFloat,
                                 quality: Double) throws -> Data {
        let scale = min(1, maxDimension / max(source.size.width, source.size.height))
        let size = NSSize(width: max(1, round(source.size.width * scale)),
                          height: max(1, round(source.size.height * scale)))
        let output = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
            return true
        }
        guard let tiff = output.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let jpeg = bitmap.representation(using: .jpeg,
                                               properties: [.compressionFactor: quality]) else {
            throw AttachmentError.unreadable
        }
        return jpeg
    }
}

enum AttachmentError: LocalizedError {
    case unreadable, empty, tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable: "The selected file cannot be read as text or an image."
        case .empty: "The selected file has no readable text."
        case .tooLarge: "The selected file is too large."
        }
    }
}
