import Foundation

struct OpenAIStreamDecoder {
    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta?
        }
        let choices: [Choice]
    }

    private var pending = Data()
    private var eventLines: [String] = []
    private(set) var receivedEvents = false

    mutating func append(_ bytes: Data) throws -> [String] {
        pending.append(bytes)
        guard pending.count < 9_000_000 else { throw AIClientError.invalidResponse }
        var fragments: [String] = []
        while let newline = pending.firstIndex(of: 10) {
            let line = String(decoding: pending[..<newline], as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            pending.removeSubrange(...newline)
            if line.isEmpty {
                fragments.append(contentsOf: finishEvent())
            } else if line.hasPrefix("data:") {
                eventLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        return fragments
    }

    mutating func finish() -> [String] {
        if !pending.isEmpty {
            let line = String(decoding: pending, as: UTF8.self)
            if line.hasPrefix("data:") {
                eventLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
            pending.removeAll()
        }
        return finishEvent()
    }

    private mutating func finishEvent() -> [String] {
        guard !eventLines.isEmpty else { return [] }
        let payload = eventLines.joined(separator: "\n")
        eventLines.removeAll()
        receivedEvents = true
        guard payload != "[DONE]", let data = payload.data(using: .utf8),
              let chunk = try? JSONDecoder().decode(Chunk.self, from: data) else { return [] }
        return chunk.choices.compactMap { $0.delta?.content }.filter { !$0.isEmpty }
    }
}
