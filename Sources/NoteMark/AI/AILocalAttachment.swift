import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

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
    let url: URL?
    let name: String
    let dataURL: String
    let thumbnailDataURL: String

    init(url: URL) throws {
        guard let source = NSImage(contentsOf: url) else {
            throw AttachmentError.unreadable
        }
        try self.init(image: source, name: url.lastPathComponent, url: url)
    }

    init(image source: NSImage, name: String, url: URL? = nil) throws {
        self.url = url
        self.name = name
        guard source.size.width > 0, source.size.height > 0 else {
            throw AttachmentError.unreadable
        }
        let jpeg = try Self.jpegData(source, maxDimension: 1600, quality: 0.78)
        guard jpeg.count <= 5_000_000 else { throw AttachmentError.tooLarge }
        dataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        let thumbnail = try Self.jpegData(source, maxDimension: 120, quality: 0.65)
        thumbnailDataURL = "data:image/jpeg;base64," + thumbnail.base64EncodedString()
    }

    static func isImageFile(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image) {
            return true
        }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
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
    case unreadable, empty, tooLarge, directory

    var errorDescription: String? {
        switch self {
        case .unreadable: L10n.tr("attachment.error.unreadable")
        case .empty: L10n.tr("attachment.error.empty")
        case .tooLarge: L10n.tr("attachment.error.tooLarge")
        case .directory: L10n.tr("attachment.error.directory")
        }
    }
}

enum AIPasteboardImporter {
    enum PasteResult {
        case none
        case imported(files: [AILocalFileAttachment], images: [AIImageAttachment], errors: [String])
    }

    private static let rasterTypes: [NSPasteboard.PasteboardType] = [
        .png,
        NSPasteboard.PasteboardType("public.jpeg"),
        NSPasteboard.PasteboardType("public.heic"),
        NSPasteboard.PasteboardType("public.webp"),
        .tiff
    ]

    static func importURLs(_ urls: [URL]) -> (files: [AILocalFileAttachment], images: [AIImageAttachment], errors: [String]) {
        var files: [AILocalFileAttachment] = []
        var images: [AIImageAttachment] = []
        var errors: [String] = []

        for url in urls {
            var isDirectory = ObjCBool(false)
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                errors.append("\(url.lastPathComponent): \(AttachmentError.unreadable.localizedDescription)")
                continue
            }
            if isDirectory.boolValue {
                errors.append("\(url.lastPathComponent): \(AttachmentError.directory.localizedDescription)")
                continue
            }
            do {
                if AIImageAttachment.isImageFile(url) {
                    images.append(try AIImageAttachment(url: url))
                } else {
                    files.append(try AILocalFileAttachment(url: url))
                }
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (files, images, errors)
    }

    static func importImageData(_ data: Data, name: String? = nil) throws -> AIImageAttachment {
        guard let image = NSImage(data: data) else {
            throw AttachmentError.unreadable
        }
        return try AIImageAttachment(image: image, name: name ?? defaultPastedImageName())
    }

    static func importAttachments(from pasteboard: NSPasteboard = .general) -> PasteResult {
        // Check copied file URLs before raster types so Finder's document-icon TIFF is ignored.
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let result = importURLs(urls)
            return .imported(files: result.files, images: result.images, errors: result.errors)
        }

        let types = pasteboard.types ?? []
        guard types.contains(where: { rasterTypes.contains($0) }) else {
            return .none
        }

        if types.contains(where: { $0 == .rtf || $0 == .rtfd }),
           let text = pasteboard.string(forType: .string)?
               .replacingOccurrences(of: "\u{FFFC}", with: "")
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            return .none
        }

        guard let image = loadRasterImage(from: pasteboard) else {
            return .none
        }

        do {
            let attachment = try AIImageAttachment(image: image, name: defaultPastedImageName())
            return .imported(files: [], images: [attachment], errors: [])
        } catch {
            return .imported(files: [], images: [], errors: [error.localizedDescription])
        }
    }

    static func defaultPastedImageName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HHmmss"
        return "image-\(formatter.string(from: now)).jpg"
    }

    private static func loadRasterImage(from pasteboard: NSPasteboard) -> NSImage? {
        for type in rasterTypes {
            if let data = pasteboard.data(forType: type),
               let image = NSImage(data: data) {
                return image
            }
        }
        return NSImage(pasteboard: pasteboard)
    }
}
