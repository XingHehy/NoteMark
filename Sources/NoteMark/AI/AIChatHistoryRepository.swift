import Combine
import Foundation

@MainActor
final class AIChatHistoryRepository: ObservableObject {
    static let shared = AIChatHistoryRepository()

    @Published private(set) var sessions: [AIChatSession] = []
    private(set) var isAvailable = true

    private init() {
        do {
            sessions = try AIChatHistoryStore.load()
        } catch {
            isAvailable = false
        }
    }

    func upsert(_ session: AIChatSession) throws {
        guard isAvailable else { throw HistoryError.unavailable }
        var updated = sessions
        updated.removeAll { $0.id == session.id }
        updated.insert(session, at: 0)
        try AIChatHistoryStore.save(updated)
        sessions = updated
    }

    func delete(_ id: UUID) throws {
        guard isAvailable else { throw HistoryError.unavailable }
        let updated = sessions.filter { $0.id != id }
        try AIChatHistoryStore.save(updated)
        sessions = updated
    }

    enum HistoryError: Error { case unavailable }
}
