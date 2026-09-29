import Foundation

enum AIChatAttachmentStore {
    private static let root = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
    )[0].appendingPathComponent("NoteMark/AIChatAttachments", isDirectory: true)

    static func archive(_ source: URL, entryID: UUID, index: Int,
                        kind: String) throws -> String {
        let folder = root.appendingPathComponent(entryID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let destination = folder.appendingPathComponent(
            "\(kind)-\(index)-\(source.lastPathComponent)"
        )
        try FileManager.default.copyItem(at: source, to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: destination.path)
        return destination.path
    }

    static func archiveImage(_ dataURL: String, entryID: UUID,
                             index: Int) throws -> String {
        guard let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { throw AttachmentStoreError.invalidImage }
        let folder = root.appendingPathComponent(entryID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let destination = folder.appendingPathComponent("image-\(index).jpg")
        try data.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: destination.path)
        return destination.path
    }

    static func remove(entryID: UUID) {
        try? FileManager.default.removeItem(
            at: root.appendingPathComponent(entryID.uuidString, isDirectory: true)
        )
    }

    static func imageDataURL(at path: String) -> String? {
        guard path.hasPrefix(root.path + "/"),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return nil
        }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }
}

private enum AttachmentStoreError: LocalizedError {
    case invalidImage

    var errorDescription: String? { "The selected image could not be saved." }
}
