import Foundation

enum AIClientError: Error { case invalidResponse }

@main
struct AIStreamSmoke {
    static func main() async throws {
        var decoder = OpenAIStreamDecoder()
        let response = """
        data: {"choices":[{"delta":{"content":"你好"}}]}

        data: {"choices":[{"delta":{"content":" **世界**"}}]}

        data: [DONE]


        """
        let bytes = Data(response.utf8)
        var fragments: [String] = []
        for index in stride(from: 0, to: bytes.count, by: 7) {
            fragments += try decoder.append(Data(bytes[index..<min(index + 7, bytes.count)]))
        }
        fragments += decoder.finish()
        precondition(fragments.joined() == "你好 **世界**")
        precondition(decoder.receivedEvents)

        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-u", "Tests/stream_server.py"]
        let output = Pipe()
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        try server.run()
        defer { server.terminate(); server.waitUntilExit() }
        var portData = Data()
        while let byte = try output.fileHandleForReading.read(upToCount: 1), !byte.isEmpty {
            if byte == Data([10]) { break }
            portData.append(byte)
        }
        guard let port = Int(String(decoding: portData, as: UTF8.self)) else {
            fatalError("Test server did not report a port")
        }
        let request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/stream")!)
        var transportDecoder = OpenAIStreamDecoder()
        var streamed = ""
        var sawTextBeforeStatus = false
        var status = 0
        for try await event in DirectHTTPTransport.stream(request, timeoutSeconds: 5) {
            switch event {
            case .data(let chunk):
                for fragment in try transportDecoder.append(chunk) {
                    streamed += fragment
                    sawTextBeforeStatus = true
                }
            case .status(let code): status = code
            }
        }
        streamed += transportDecoder.finish().joined()
        precondition(status == 200 && streamed == "你好 **世界**" && sawTextBeforeStatus)
        print("Passed: fragmented SSE decoding and direct HTTP streaming")
    }
}
