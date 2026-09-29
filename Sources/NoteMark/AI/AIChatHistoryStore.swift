import Foundation

enum AIChatHistoryStore {
    static func load() throws -> [AIChatSession] {
        let file = historyURL()
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([AIChatSession].self, from: Data(contentsOf: file))
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func save(_ sessions: [AIChatSession]) throws {
        let file = historyURL()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let data = try JSONEncoder().encode(sessions)
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: file.path)
    }

    private static func historyURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NoteMark", isDirectory: true)
            .appendingPathComponent("ai-chat-history.json")
    }
}
