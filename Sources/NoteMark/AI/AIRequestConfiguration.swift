import CFNetwork
import Foundation
import Network

enum AIProxyResolution {
    case direct
    case explicit(URL)
    case system

    var logState: String {
        switch self {
        case .direct: "direct"
        case .explicit: "proxy"
        case .system: "system-proxy"
        }
    }
}

enum AIRequestConfigurationError: LocalizedError {
    case missingProxy
    case invalidProxy
    case invalidHeaders
    case invalidLimits

    var errorDescription: String? {
        switch self {
        case .missingProxy: "Proxy is enabled, but no proxy address was found. Enter a proxy address."
        case .invalidProxy: "Use an HTTP, HTTPS, or SOCKS5 proxy URL without embedded credentials."
        case .invalidHeaders: "Extra headers must be a JSON object of string values. Authentication headers cannot be overridden."
        case .invalidLimits: "Timeout must be 1–600 seconds and retries must be 0–10."
        }
    }
}

struct AIRequestConfiguration {
    let proxy: AIProxyResolution
    let timeoutSeconds: Int
    let retryCount: Int
    let headers: [String: String]

    init(provider: AIProviderConfiguration, global: AIGlobalNetworkSettings) throws {
        timeoutSeconds = provider.timeoutSeconds ?? global.timeoutSeconds
        retryCount = provider.retryCount ?? global.retryCount
        guard (1...600).contains(timeoutSeconds), (0...10).contains(retryCount) else {
            throw AIRequestConfigurationError.invalidLimits
        }
        headers = try Self.headers(from: provider.extraHeadersJSON)

        let proxyEnabled: Bool
        let address: String
        switch provider.proxyStrategy {
        case .disabled:
            proxyEnabled = false
            address = ""
        case .enabled:
            proxyEnabled = true
            address = provider.proxyURL
        case .inherit:
            proxyEnabled = global.proxyEnabled
            address = global.proxyURL
        }
        proxy = try Self.resolveProxy(enabled: proxyEnabled, address: address,
                                      environmentURL: Self.environmentProxy(),
                                      systemAvailable: Self.hasSystemProxy())
    }

    static func resolveProxy(enabled: Bool, address: String, environmentURL: URL?,
                             systemAvailable: Bool) throws -> AIProxyResolution {
        guard enabled else { return .direct }
        if !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let url = proxyURL(address) else { throw AIRequestConfigurationError.invalidProxy }
            return .explicit(url)
        }
        if let environmentURL { return .explicit(environmentURL) }
        if systemAvailable { return .system }
        throw AIRequestConfigurationError.missingProxy
    }

    static func headers(from json: String) throws -> [String: String] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let headers = object as? [String: String] else {
            throw AIRequestConfigurationError.invalidHeaders
        }
        let reserved = Set(["authorization", "proxy-authorization", "content-type", "host", "cookie",
                            "x-api-key", "api-key", "x-auth-token"])
        let allowedNames = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!#$%&'*+-.^_`|~")
        guard headers.allSatisfy({ name, value in
            !name.isEmpty && !reserved.contains(name.lowercased()) &&
            name.unicodeScalars.allSatisfy(allowedNames.contains) &&
            !value.contains(where: { "\r\n".contains($0) })
        }) else { throw AIRequestConfigurationError.invalidHeaders }
        return headers
    }

    static func isValidProxyURL(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || proxyURL(value) != nil
    }

    private static func proxyURL(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(),
              ["http", "https", "socks5", "socks5h", "socks"].contains(scheme),
              parts.host != nil, parts.port.map({ (1...65535).contains($0) }) ?? true,
              parts.user == nil, parts.password == nil,
              parts.path.isEmpty, parts.query == nil, parts.fragment == nil else { return nil }
        return parts.url
    }

    private static func environmentProxy() -> URL? {
        let environment = ProcessInfo.processInfo.environment
        for name in ["HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"] {
            if let value = environment[name], let url = proxyURL(value) { return url }
        }
        return nil
    }

    private static func hasSystemProxy() -> Bool {
        guard let values = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return false
        }
        let flags = [kCFNetworkProxiesHTTPEnable, kCFNetworkProxiesHTTPSEnable,
                     kCFNetworkProxiesSOCKSEnable, kCFNetworkProxiesProxyAutoConfigEnable,
                     kCFNetworkProxiesProxyAutoDiscoveryEnable]
        return flags.contains { (values[$0 as String] as? NSNumber)?.boolValue == true }
    }

    func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = TimeInterval(timeoutSeconds)
        configuration.timeoutIntervalForResource = TimeInterval(timeoutSeconds)
        switch proxy {
        case .direct:
            configuration.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 0,
                kCFNetworkProxiesHTTPSEnable as String: 0,
                kCFNetworkProxiesSOCKSEnable as String: 0,
                kCFNetworkProxiesProxyAutoConfigEnable as String: 0,
                kCFNetworkProxiesProxyAutoDiscoveryEnable as String: 0
            ]
        case .explicit(let url):
            guard let host = url.host else { break }
            let isSocks = ["socks5", "socks5h", "socks"].contains(url.scheme?.lowercased() ?? "")
            let port = url.port ?? (isSocks ? 1080 : (url.scheme == "https" ? 443 : 80))
            guard
                  let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) else { break }
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: endpointPort)
            if isSocks {
                configuration.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: endpoint)]
            } else {
                configuration.proxyConfigurations = [ProxyConfiguration(
                    httpCONNECTProxy: endpoint,
                    tlsOptions: url.scheme == "https" ? NWProtocolTLS.Options() : nil
                )]
            }
        case .system:
            break
        }
        return URLSession(configuration: configuration)
    }
}
