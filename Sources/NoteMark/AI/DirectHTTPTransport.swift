import Foundation

// URLSession can still apply a machine-wide proxy despite connectionProxyDictionary.
// For an explicitly direct provider, curl's --noproxy option isolates the request.
// Headers and request body are passed over stdin, never through process arguments.
enum DirectHTTPTransport {
    enum StreamEvent {
        case data(Data)
        case status(Int)
    }

    static func stream(_ request: URLRequest, timeoutSeconds: Int)
        -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    try runStreaming(request, timeoutSeconds: timeoutSeconds,
                                     continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func send(_ request: URLRequest, timeoutSeconds: Int) async throws
        -> (data: Data, status: Int) {
        try await Task.detached(priority: .userInitiated) {
            try run(request, timeoutSeconds: timeoutSeconds)
        }.value
    }

    private static func run(_ request: URLRequest, timeoutSeconds: Int) throws
        -> (data: Data, status: Int) {
        guard let url = request.url else { throw URLError(.badURL) }
        let marker = "\nNOTEMARK_STATUS_\(UUID().uuidString):"
        let config = try curlConfig(for: request, url: url)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["--disable", "--config", "-", "--noproxy", "*",
                             "--max-time", String(timeoutSeconds), "--silent",
                             "--http1.1", "--write-out", marker + "%{http_code}"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: Data(config.utf8))
            try input.fileHandleForWriting.close()
        } catch {
            process.terminate()
            throw error
        }
        let response = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw URLError(process.terminationStatus == 28 ? .timedOut : .cannotConnectToHost)
        }
        guard let markerData = marker.data(using: .utf8),
              let markerRange = response.range(of: markerData, options: .backwards),
              let status = Int(String(decoding: response[markerRange.upperBound...], as: UTF8.self))
        else { throw URLError(.badServerResponse) }
        return (Data(response[..<markerRange.lowerBound]), status)
    }

    private static func runStreaming(_ request: URLRequest, timeoutSeconds: Int,
                                     continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) throws {
        guard let url = request.url else { throw URLError(.badURL) }
        let marker = "\nNOTEMARK_STATUS_\(UUID().uuidString):"
        let config = try curlConfig(for: request, url: url)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["--disable", "--config", "-", "--noproxy", "*",
                             "--max-time", String(timeoutSeconds), "--silent",
                             "--no-buffer", "--http1.1", "--write-out", marker + "%{http_code}"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: Data(config.utf8))
            try input.fileHandleForWriting.close()
        } catch {
            process.terminate()
            throw error
        }
        var tail = Data()
        let reserved = marker.utf8.count + 3
        while let chunk = try output.fileHandleForReading.read(upToCount: 8192), !chunk.isEmpty {
            if Task.isCancelled {
                process.terminate()
                throw CancellationError()
            }
            tail.append(chunk)
            if tail.count > reserved {
                let count = tail.count - reserved
                continuation.yield(.data(Data(tail.prefix(count))))
                tail.removeFirst(count)
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw URLError(process.terminationStatus == 28 ? .timedOut : .cannotConnectToHost)
        }
        guard let markerData = marker.data(using: .utf8),
              let markerRange = tail.range(of: markerData, options: .backwards),
              let status = Int(String(decoding: tail[markerRange.upperBound...], as: UTF8.self))
        else { throw URLError(.badServerResponse) }
        let finalBody = Data(tail[..<markerRange.lowerBound])
        if !finalBody.isEmpty { continuation.yield(.data(finalBody)) }
        continuation.yield(.status(status))
    }

    private static func curlConfig(for request: URLRequest, url: URL) throws -> String {
        var config = "url = \(quoted(url.absoluteString))\n"
        config += "request = \(quoted(request.httpMethod ?? "GET"))\n"
        for (name, value) in (request.allHTTPHeaderFields ?? [:]).sorted(by: { $0.key < $1.key }) {
            config += "header = \(quoted("\(name): \(value)"))\n"
        }
        if let body = request.httpBody {
            guard let content = String(data: body, encoding: .utf8),
                  content.utf8.count < 9_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
            config += "data-binary = \(quoted(content))\n"
        }
        return config
    }

    private static func quoted(_ text: String) -> String {
        var result = "\""
        for character in text {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        return result + "\""
    }
}
