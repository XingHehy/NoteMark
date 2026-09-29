import Foundation

enum AIChatHistoryStore {
    static func load() throws -> [AIChatSession] {
        let file = historyURL()
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([AIChatSession].self, from: Data(contentsOf: file))
            .map(hydrateImages)
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func save(_ sessions: [AIChatSession]) throws {
        let file = historyURL()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let data = try JSONEncoder().encode(sessions.map(stripArchivedImages))
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: file.path)
    }

    private static func stripArchivedImages(_ session: AIChatSession) -> AIChatSession {
        var result = session
        for entry in session.messages {
            guard let refs = entry.imageReferences else { continue }
            for ref in refs where ref.archivedPath != nil {
                guard result.conversation.indices.contains(ref.conversationIndex) else { continue }
                let original = result.conversation[ref.conversationIndex]
                var urls = original.imageURLs
                guard urls.indices.contains(ref.imageIndex) else { continue }
                urls[ref.imageIndex] = ""
                result.conversation[ref.conversationIndex] = .init(
                    role: original.role, content: original.content, imageURLs: urls
                )
            }
        }
        return result
    }

    private static func hydrateImages(_ session: AIChatSession) -> AIChatSession {
        var result = session
        for entry in session.messages {
            guard let refs = entry.imageReferences else { continue }
            for ref in refs {
                guard let path = ref.archivedPath,
                      result.conversation.indices.contains(ref.conversationIndex) else { continue }
                let dataURL = AIChatAttachmentStore.imageDataURL(at: path)
                    ?? ref.thumbnailDataURL
                let original = result.conversation[ref.conversationIndex]
                var urls = original.imageURLs
                guard urls.indices.contains(ref.imageIndex), urls[ref.imageIndex].isEmpty else {
                    continue
                }
                urls[ref.imageIndex] = dataURL
                result.conversation[ref.conversationIndex] = .init(
                    role: original.role, content: original.content, imageURLs: urls
                )
            }
        }
        return result
    }

    private static func historyURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NoteMark", isDirectory: true)
            .appendingPathComponent("ai-chat-history.json")
    }
}
