import Foundation
import OSLog

enum AIClientError: LocalizedError {
    case invalidBaseURL
    case noModel
    case invalidResponse
    case server(String)
    case badGateway(viaProxy: Bool)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "Invalid provider URL"
        case .noModel: "No AI model is configured"
        case .invalidResponse: "The provider returned an unexpected response"
        case .server(let message): message
        case .badGateway(let viaProxy):
            viaProxy ? "HTTP 502 through a proxy" : "HTTP 502 from the API gateway"
        }
    }
}

struct OpenAICompatibleClient {
    struct Message: Codable {
        let role: String
        let content: String
        let imageURLs: [String]

        init(role: String, content: String, imageURLs: [String] = []) {
            self.role = role
            self.content = content
            self.imageURLs = imageURLs
        }

        private enum CodingKeys: String, CodingKey { case role, content }
        private struct ContentPart: Codable {
            let type: String
            let text: String?
            let image_url: ImageURL?
            struct ImageURL: Codable { let url: String }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            role = try container.decode(String.self, forKey: .role)
            if let text = try? container.decode(String.self, forKey: .content) {
                content = text
                imageURLs = []
            } else {
                let parts = try container.decode([ContentPart].self, forKey: .content)
                content = parts.compactMap(\.text).joined(separator: "\n")
                imageURLs = parts.compactMap { $0.image_url?.url }
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(role, forKey: .role)
            if imageURLs.isEmpty {
                try container.encode(content, forKey: .content)
            } else {
                let parts = [ContentPart(type: "text", text: content, image_url: nil)] +
                    imageURLs.map { ContentPart(type: "image_url", text: nil,
                                                image_url: .init(url: $0)) }
                try container.encode(parts, forKey: .content)
            }
        }
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [Message]
        let stream: Bool
    }

    private struct ResponseBody: Decodable {
        struct Choice: Decodable {
            struct Reply: Decodable { let content: String? }
            let message: Reply
        }
        let choices: [Choice]
    }

    private struct ModelsBody: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let message: String }
        let error: Detail
    }

    private static let log = Logger(subsystem: "dev.notemark.app", category: "ai.network")

    func complete(messages: [Message], choice: AIModelChoice, apiKey: String,
                  global: AIGlobalNetworkSettings) async throws -> String {
        let modelID = choice.model.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { throw AIClientError.noModel }
        let body = try JSONEncoder().encode(RequestBody(
            model: modelID,
            messages: [Message(role: "system", content: choice.provider.systemPrompt)] + messages,
            stream: false
        ))
        let data = try await perform(path: "chat/completions", method: "POST", body: body,
                                     provider: choice.provider, model: modelID,
                                     apiKey: apiKey, global: global)
        guard let content = (try? JSONDecoder().decode(ResponseBody.self, from: data))?
            .choices.first?.message.content else {
            Self.log.error("model=\(modelID, privacy: .public) status=200 error=invalid-response")
            throw AIClientError.invalidResponse
        }
        return content
    }

    func completeStreaming(messages: [Message], choice: AIModelChoice, apiKey: String,
                           global: AIGlobalNetworkSettings,
                           onUpdate: @escaping @MainActor (String) -> Void) async throws -> String {
        let modelID = choice.model.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { throw AIClientError.noModel }
        let base = choice.provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard AIProviderStore.isAllowedBaseURL(base), let baseURL = URL(string: base) else {
            throw AIClientError.invalidBaseURL
        }
        let endpoint = baseURL.appendingPathComponent("chat/completions")
        let settings = try AIRequestConfiguration(provider: choice.provider, global: global)
        let body = try JSONEncoder().encode(RequestBody(
            model: modelID,
            messages: [Message(role: "system", content: choice.provider.systemPrompt)] + messages,
            stream: true
        ))
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = TimeInterval(settings.timeoutSeconds)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in settings.headers { request.setValue(value, forHTTPHeaderField: name) }

        let origin = "\(endpoint.scheme ?? "")://\(endpoint.host ?? "")\(endpoint.port.map { ":\($0)" } ?? "")"
        for attempt in 0...settings.retryCount {
            let started = Date()
            var decoder = OpenAIStreamDecoder()
            var responseData = Data()
            var reply = ""
            var status = 0
            var lastPublished = Date.distantPast
            do {
                switch settings.proxy {
                case .direct:
                    for try await event in DirectHTTPTransport.stream(
                        request, timeoutSeconds: settings.timeoutSeconds
                    ) {
                        switch event {
                        case .data(let chunk):
                            responseData.append(chunk)
                            for fragment in try decoder.append(chunk) {
                                reply += fragment
                                if Date().timeIntervalSince(lastPublished) >= 0.06 {
                                    await onUpdate(reply)
                                    lastPublished = Date()
                                }
                            }
                        case .status(let code): status = code
                        }
                    }
                case .explicit, .system:
                    let session = settings.makeSession()
                    defer { session.finishTasksAndInvalidate() }
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIClientError.invalidResponse
                    }
                    status = http.statusCode
                    var line = Data()
                    for try await byte in bytes {
                        line.append(byte)
                        if byte == 10 {
                            responseData.append(line)
                            for fragment in try decoder.append(line) {
                                reply += fragment
                                if Date().timeIntervalSince(lastPublished) >= 0.06 {
                                    await onUpdate(reply)
                                    lastPublished = Date()
                                }
                            }
                            line.removeAll(keepingCapacity: true)
                        }
                    }
                    if !line.isEmpty {
                        responseData.append(line)
                        for fragment in try decoder.append(line) {
                            reply += fragment
                            if Date().timeIntervalSince(lastPublished) >= 0.06 {
                                await onUpdate(reply)
                                lastPublished = Date()
                            }
                        }
                    }
                }
                for fragment in decoder.finish() {
                    reply += fragment
                }
                if !reply.isEmpty { await onUpdate(reply) }
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                Self.log.info("origin=\(origin, privacy: .public) endpoint=chat/completions model=\(modelID, privacy: .public) proxy=\(settings.proxy.logState, privacy: .public) status=\(status) duration_ms=\(elapsed) attempt=\(attempt + 1)")
                if (200...299).contains(status) {
                    if decoder.receivedEvents {
                        guard !reply.isEmpty else { throw AIClientError.invalidResponse }
                        return reply
                    }
                    if let content = (try? JSONDecoder().decode(ResponseBody.self, from: responseData))?
                        .choices.first?.message.content {
                        await onUpdate(content)
                        return content
                    }
                    throw AIClientError.invalidResponse
                }
                if attempt < settings.retryCount && (status == 429 || (500...599).contains(status)) {
                    await onUpdate("")
                    try await pause(after: attempt)
                    continue
                }
                if status == 502 {
                    throw AIClientError.badGateway(viaProxy: {
                        if case .direct = settings.proxy { return false }
                        return true
                    }())
                }
                let message = (try? JSONDecoder().decode(ErrorBody.self, from: responseData))?
                    .error.message ?? "HTTP \(status)"
                throw AIClientError.server(message)
            } catch {
                if error is CancellationError { throw error }
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                if let urlError = error as? URLError {
                    Self.log.error("origin=\(origin, privacy: .public) endpoint=chat/completions model=\(modelID, privacy: .public) proxy=\(settings.proxy.logState, privacy: .public) status=0 duration_ms=\(elapsed) error=transport-\(urlError.code.rawValue) attempt=\(attempt + 1)")
                    if urlError.code != .cancelled && attempt < settings.retryCount {
                        await onUpdate("")
                        try await pause(after: attempt)
                        continue
                    }
                }
                throw error
            }
        }
        throw AIClientError.invalidResponse
    }

    func listModels(provider: AIProviderConfiguration, apiKey: String,
                    global: AIGlobalNetworkSettings) async throws -> [String] {
        let data = try await perform(path: "models", method: "GET", body: nil,
                                     provider: provider, model: "model-list",
                                     apiKey: apiKey, global: global)
        guard let models = try? JSONDecoder().decode(ModelsBody.self, from: data) else {
            Self.log.error("model=model-list status=200 error=invalid-response")
            throw AIClientError.invalidResponse
        }
        return models.data.map(\.id).sorted()
    }

    func testConnection(choice: AIModelChoice, apiKey: String,
                        global: AIGlobalNetworkSettings) async throws {
        _ = try await complete(messages: [Message(role: "user", content: "Reply with OK.")],
                               choice: choice, apiKey: apiKey, global: global)
    }

    private func perform(path: String, method: String, body: Data?,
                         provider: AIProviderConfiguration, model: String,
                         apiKey: String, global: AIGlobalNetworkSettings) async throws -> Data {
        let base = provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard AIProviderStore.isAllowedBaseURL(base), let baseURL = URL(string: base) else {
            throw AIClientError.invalidBaseURL
        }
        let endpoint = baseURL.appendingPathComponent(path)
        let logOrigin = "\(endpoint.scheme ?? "")://\(endpoint.host ?? "")\(endpoint.port.map { ":\($0)" } ?? "")"
        let settings: AIRequestConfiguration
        do {
            settings = try AIRequestConfiguration(provider: provider, global: global)
        } catch {
            Self.log.error("origin=\(logOrigin, privacy: .public) endpoint=\(path, privacy: .public) model=\(model, privacy: .public) proxy=unresolved status=0 duration_ms=0 error=configuration")
            throw error
        }
        let session = settings.makeSession()
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = TimeInterval(settings.timeoutSeconds)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in settings.headers { request.setValue(value, forHTTPHeaderField: name) }

        // Never log request headers, body, proxy address, or response body.
        for attempt in 0...settings.retryCount {
            let started = Date()
            do {
                let data: Data
                let status: Int
                switch settings.proxy {
                case .direct:
                    (data, status) = try await DirectHTTPTransport.send(
                        request, timeoutSeconds: settings.timeoutSeconds
                    )
                case .explicit, .system:
                    let (received, response) = try await session.data(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIClientError.invalidResponse
                    }
                    data = received
                    status = http.statusCode
                }
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                Self.log.info("origin=\(logOrigin, privacy: .public) endpoint=\(path, privacy: .public) model=\(model, privacy: .public) proxy=\(settings.proxy.logState, privacy: .public) status=\(status) duration_ms=\(elapsed) attempt=\(attempt + 1)")
                if (200...299).contains(status) { return data }
                if attempt < settings.retryCount && (status == 429 || (500...599).contains(status)) {
                    try await pause(after: attempt)
                    continue
                }
                if status == 502 {
                    if case .direct = settings.proxy {
                        throw AIClientError.badGateway(viaProxy: false)
                    }
                    throw AIClientError.badGateway(viaProxy: true)
                }
                let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error.message
                    ?? "HTTP \(status)"
                throw AIClientError.server(message)
            } catch {
                if error is CancellationError { throw error }
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                if let urlError = error as? URLError {
                    Self.log.error("origin=\(logOrigin, privacy: .public) endpoint=\(path, privacy: .public) model=\(model, privacy: .public) proxy=\(settings.proxy.logState, privacy: .public) status=0 duration_ms=\(elapsed) error=transport-\(urlError.code.rawValue) attempt=\(attempt + 1)")
                    if urlError.code != .cancelled && attempt < settings.retryCount {
                        try await pause(after: attempt)
                        continue
                    }
                }
                throw error
            }
        }
        throw AIClientError.invalidResponse
    }

    private func pause(after attempt: Int) async throws {
        let delay = min(0.4 * pow(2, Double(attempt)), 3.0)
        try await Task.sleep(for: .seconds(delay))
    }
}
