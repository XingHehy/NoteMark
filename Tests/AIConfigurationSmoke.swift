import Foundation

@main
enum AIConfigurationSmoke {
    static func main() throws {
        var global = AIGlobalNetworkSettings()
        global.proxyEnabled = true
        global.proxyURL = "http://127.0.0.1:7890"
        global.timeoutSeconds = 45
        global.retryCount = 3

        var provider = AIProviderConfiguration(
            name: "Example", baseURL: "https://example.com/v1",
            models: [AIModelConfiguration(name: "Chat", modelID: "chat")]
        )
        precondition(AIProviderStore.isAllowedBaseURL("http://example.com:8080/v1"))
        precondition(AIProviderStore.isAllowedBaseURL("https://example.com/v1"))
        precondition(!AIProviderStore.isAllowedBaseURL("ftp://example.com/v1"))
        precondition(!AIProviderStore.isAllowedBaseURL("http://user:pass@example.com/v1"))
        let inherited = try AIRequestConfiguration(provider: provider, global: global)
        precondition(inherited.timeoutSeconds == 45 && inherited.retryCount == 3)
        if case .explicit(let url) = inherited.proxy {
            precondition(url.port == 7890)
        } else { fatalError("Global proxy was not inherited") }

        provider.proxyStrategy = .enabled
        provider.proxyURL = "socks5://127.0.0.1:1080"
        provider.timeoutSeconds = 12
        provider.retryCount = 0
        let independent = try AIRequestConfiguration(provider: provider, global: global)
        precondition(independent.timeoutSeconds == 12 && independent.retryCount == 0)
        if case .explicit(let url) = independent.proxy {
            precondition(url.scheme == "socks5")
        } else { fatalError("Independent proxy was not used") }
        let proxiedSession = independent.makeSession()
        precondition(proxiedSession.configuration.proxyConfigurations.count == 1)
        proxiedSession.invalidateAndCancel()
        precondition(AIRequestConfiguration.isValidProxyURL("socks5h://127.0.0.1:1080"))

        provider.proxyStrategy = .disabled
        let direct = try AIRequestConfiguration(provider: provider, global: global)
        if case .direct = direct.proxy {} else { fatalError("Direct policy was ignored") }
        let directSession = direct.makeSession()
        precondition(directSession.configuration.connectionProxyDictionary != nil)
        directSession.invalidateAndCancel()

        let environment = URL(string: "http://127.0.0.1:8080")!
        let fallback = try AIRequestConfiguration.resolveProxy(
            enabled: true, address: "", environmentURL: environment, systemAvailable: true
        )
        if case .explicit(let url) = fallback {
            precondition(url.port == 8080)
        } else { fatalError("Environment proxy was not preferred") }
        let system = try AIRequestConfiguration.resolveProxy(
            enabled: true, address: "", environmentURL: nil, systemAvailable: true
        )
        if case .system = system {} else { fatalError("System proxy was not used") }
        do {
            _ = try AIRequestConfiguration.resolveProxy(
                enabled: true, address: "", environmentURL: nil, systemAvailable: false
            )
            fatalError("Missing proxy did not fail")
        } catch AIRequestConfigurationError.missingProxy {}

        let legacy = """
        {"id":"00000000-0000-0000-0000-000000000001","name":"Old","baseURL":"https://example.com/v1","models":[]}
        """
        let migrated = try JSONDecoder().decode(AIProviderConfiguration.self, from: Data(legacy.utf8))
        precondition(migrated.proxyStrategy == .inherit)
        precondition(migrated.isEnabled)
        precondition(migrated.timeoutSeconds == nil && migrated.retryCount == nil)
        precondition(migrated.extraHeadersJSON == "{}")
        precondition(migrated.systemPrompt == AIProviderConfiguration.builtInSystemPrompt)

        let headers = try AIRequestConfiguration.headers(from: "{\"X-Project\":\"notes\"}")
        precondition(headers["X-Project"] == "notes")
        for invalid in ["{\"Authorization\":\"secret\"}", "{\"X-Test\":42}"] {
            do {
                _ = try AIRequestConfiguration.headers(from: invalid)
                fatalError("Invalid header configuration was accepted")
            } catch AIRequestConfigurationError.invalidHeaders {}
        }
        let secretBundle = AISecretsBundle(
            apiKeys: [provider.id.uuidString: "test-key"],
            headers: [provider.id.uuidString: "{\"X-Project\":\"notes\"}"]
        )
        let encodedSecrets = try JSONEncoder().encode(secretBundle)
        let decodedSecrets = try JSONDecoder().decode(AISecretsBundle.self,
                                                      from: encodedSecrets)
        precondition(decodedSecrets == secretBundle)
        precondition(String(decoding: encodedSecrets, as: UTF8.self)
            .contains(provider.id.uuidString))
        print("Passed: proxy precedence, fallback, limits, legacy metadata, headers, and bundled secrets")
    }
}
