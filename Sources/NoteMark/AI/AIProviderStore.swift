import Combine
import Foundation
import Security

enum AIProxyStrategy: String, Codable, CaseIterable, Identifiable {
    case inherit, enabled, disabled
    var id: String { rawValue }
}

struct AIGlobalNetworkSettings: Codable, Equatable {
    var proxyEnabled = false
    var proxyURL = ""
    var timeoutSeconds = 30
    var retryCount = 1
}

enum AIProviderStoreError: LocalizedError {
    case incompleteConfiguration
    case invalidURL
    case keychain(OSStatus)
    case invalidNetworkSettings
    case invalidHeaders
    case accessDeclined
    case invalidSecretData

    var errorDescription: String? {
        switch self {
        case .incompleteConfiguration: "Enter a provider name, base URL, and at least one model with a name and ID."
        case .invalidURL: "Use a valid HTTP or HTTPS API URL without credentials or query parameters."
        case .keychain(let status):
            "Could not save secure AI settings: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")"
        case .invalidNetworkSettings: "Timeout must be 1–600 seconds and retries must be 0–10. Check proxy addresses."
        case .invalidHeaders: "Extra headers must be a JSON object of string values. Authentication headers cannot be overridden."
        case .accessDeclined: "Keychain access was postponed. Allow it before using saved AI providers."
        case .invalidSecretData: "The saved AI credentials could not be read."
        }
    }
}

struct AISecretsBundle: Codable, Equatable {
    var apiKeys: [String: String]
    var headers: [String: String]
}

struct AIModelConfiguration: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var modelID: String
}

struct AIProviderConfiguration: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var isEnabled = true
    var baseURL: String
    var models: [AIModelConfiguration]
    var systemPrompt = Self.builtInSystemPrompt
    var extraHeadersJSON = "{}"
    var proxyStrategy: AIProxyStrategy = .inherit
    var proxyURL = ""
    var timeoutSeconds: Int? = nil
    var retryCount: Int? = nil

    static let builtInSystemPrompt = "You help users write and understand Apple Notes. Respond in the language of the user's request unless they ask otherwise."

    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, baseURL, models, systemPrompt, extraHeadersJSON
        case proxyStrategy, proxyURL, timeoutSeconds, retryCount
    }

    init(id: UUID = UUID(), name: String, baseURL: String, models: [AIModelConfiguration]) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.models = models
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        isEnabled = try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        baseURL = try values.decode(String.self, forKey: .baseURL)
        models = try values.decode([AIModelConfiguration].self, forKey: .models)
        systemPrompt = try values.decodeIfPresent(String.self, forKey: .systemPrompt)
            ?? Self.builtInSystemPrompt
        extraHeadersJSON = try values.decodeIfPresent(String.self, forKey: .extraHeadersJSON) ?? "{}"
        proxyStrategy = try values.decodeIfPresent(AIProxyStrategy.self, forKey: .proxyStrategy) ?? .inherit
        proxyURL = try values.decodeIfPresent(String.self, forKey: .proxyURL) ?? ""
        timeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .timeoutSeconds)
        retryCount = try values.decodeIfPresent(Int.self, forKey: .retryCount)
    }
}

struct AIModelChoice: Identifiable, Hashable {
    let provider: AIProviderConfiguration
    let model: AIModelConfiguration

    var id: String { provider.id.uuidString + ":" + model.id.uuidString }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum AIQuickAction: String, CaseIterable, Identifiable {
    case explain, rewrite, summarize
    var id: String { rawValue }
}

@MainActor
final class AIProviderStore: ObservableObject {
    static let shared = AIProviderStore()
    private static let secretsService = "dev.notemark.app.ai.secrets"
    private static let secretsAccount = "providers"

    @Published private(set) var providers: [AIProviderConfiguration] = []
    @Published private(set) var globalNetwork = AIGlobalNetworkSettings()
    private var cachedKeys: [UUID: String] = [:]
    private var secretsLoaded = false
    @Published var selectedChoiceID: String {
        didSet { UserDefaults.standard.set(selectedChoiceID, forKey: "ai.selectedChoiceID") }
    }
    @Published private(set) var defaultChoiceID: String
    @Published private(set) var quickChoiceIDs: [String: String]

    var choices: [AIModelChoice] {
        providers.filter(\.isEnabled).flatMap { provider in
            provider.models.filter { !$0.modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .map { AIModelChoice(provider: provider, model: $0) }
        }
    }

    var selectedChoice: AIModelChoice? {
        choices.first { $0.id == selectedChoiceID } ?? defaultChoice
    }

    var defaultChoice: AIModelChoice? {
        choices.first { $0.id == defaultChoiceID } ?? choices.first
    }

    func quickChoiceID(for action: AIQuickAction) -> String {
        let id = quickChoiceIDs[action.rawValue] ?? ""
        return choices.contains(where: { $0.id == id }) ? id : ""
    }

    func choice(for action: AIQuickAction) -> AIModelChoice? {
        choices.first { $0.id == quickChoiceID(for: action) } ?? defaultChoice
    }

    func choice(id: String) -> AIModelChoice? {
        choices.first { $0.id == id }
    }

    func setDefaultChoiceID(_ id: String) {
        guard choices.contains(where: { $0.id == id }) else { return }
        defaultChoiceID = id
        selectedChoiceID = id
        UserDefaults.standard.set(id, forKey: "ai.defaultChoiceID")
    }

    func setQuickChoiceID(_ id: String, for action: AIQuickAction) {
        guard id.isEmpty || choices.contains(where: { $0.id == id }) else { return }
        if id.isEmpty { quickChoiceIDs.removeValue(forKey: action.rawValue) }
        else { quickChoiceIDs[action.rawValue] = id }
        UserDefaults.standard.set(quickChoiceIDs, forKey: "ai.quickChoiceIDs")
    }

    private init() {
        let savedDefaultChoiceID = UserDefaults.standard.string(forKey: "ai.defaultChoiceID")
            ?? UserDefaults.standard.string(forKey: "ai.selectedChoiceID") ?? ""
        defaultChoiceID = savedDefaultChoiceID
        quickChoiceIDs = UserDefaults.standard.dictionary(forKey: "ai.quickChoiceIDs") as? [String: String] ?? [:]
        selectedChoiceID = savedDefaultChoiceID
        if let data = UserDefaults.standard.data(forKey: "ai.providers"),
           let saved = try? JSONDecoder().decode([AIProviderConfiguration].self, from: data) {
            providers = saved
        }
        if let data = UserDefaults.standard.data(forKey: "ai.globalNetwork"),
           let saved = try? JSONDecoder().decode(AIGlobalNetworkSettings.self, from: data) {
            globalNetwork = saved
        }
    }

    func ensureSecretsAvailable(language: AppLanguage) throws {
        guard !secretsLoaded else { return }
        guard !providers.isEmpty else {
            secretsLoaded = true
            return
        }
        guard AIKeychainNotice.confirm(language: language) else {
            throw AIProviderStoreError.accessDeclined
        }
        let saved = try Self.readSecret(
            service: Self.secretsService, account: Self.secretsAccount
        )
        let secrets: AISecretsBundle
        if let saved {
            guard let decoded = try? JSONDecoder().decode(
                AISecretsBundle.self, from: Data(saved.utf8)
            ) else { throw AIProviderStoreError.invalidSecretData }
            secrets = decoded
        } else {
            secrets = AISecretsBundle(apiKeys: [:], headers: [:])
        }
        var restored = providers
        for index in restored.indices {
            restored[index].extraHeadersJSON =
                secrets.headers[restored[index].id.uuidString] ?? "{}"
        }
        cachedKeys = Dictionary(uniqueKeysWithValues: providers.map {
            ($0.id, secrets.apiKeys[$0.id.uuidString] ?? "")
        })
        providers = restored
        secretsLoaded = true
    }

    func updateGlobalNetwork(_ value: AIGlobalNetworkSettings) throws {
        guard (1...600).contains(value.timeoutSeconds), (0...10).contains(value.retryCount),
              AIRequestConfiguration.isValidProxyURL(value.proxyURL) else {
            throw AIProviderStoreError.invalidNetworkSettings
        }
        globalNetwork = value
        UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: "ai.globalNetwork")
    }

    func replaceProviders(with newProviders: [AIProviderConfiguration],
                          apiKeys: [UUID: String],
                          globalNetwork newGlobal: AIGlobalNetworkSettings) throws {
        guard providers.isEmpty || secretsLoaded else { throw AIProviderStoreError.accessDeclined }
        guard (1...600).contains(newGlobal.timeoutSeconds), (0...10).contains(newGlobal.retryCount),
              AIRequestConfiguration.isValidProxyURL(newGlobal.proxyURL) else {
            throw AIProviderStoreError.invalidNetworkSettings
        }
        for provider in newProviders {
            guard !provider.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !provider.models.isEmpty,
                  provider.models.allSatisfy({
                      !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !$0.modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  }) else { throw AIProviderStoreError.incompleteConfiguration }
            guard Self.isAllowedBaseURL(provider.baseURL) else {
                throw AIProviderStoreError.invalidURL
            }
            guard AIRequestConfiguration.isValidProxyURL(provider.proxyURL),
                  provider.timeoutSeconds.map({ (1...600).contains($0) }) ?? true,
                  provider.retryCount.map({ (0...10).contains($0) }) ?? true else {
                throw AIProviderStoreError.invalidNetworkSettings
            }
            guard (try? AIRequestConfiguration.headers(from: provider.extraHeadersJSON)) != nil else {
                throw AIProviderStoreError.invalidHeaders
            }
        }
        // Custom headers may contain secrets. Keep the JSON in Keychain with the API key.
        let metadata = newProviders.map { provider in
            var copy = provider
            copy.extraHeadersJSON = "{}"
            return copy
        }
        let data = try JSONEncoder().encode(metadata)
        let globalData = try JSONEncoder().encode(newGlobal)
        let secrets = AISecretsBundle(
            apiKeys: Dictionary(uniqueKeysWithValues: newProviders.map {
                ($0.id.uuidString, apiKeys[$0.id] ?? "")
            }),
            headers: Dictionary(uniqueKeysWithValues: newProviders.map {
                ($0.id.uuidString, $0.extraHeadersJSON)
            })
        )
        try Self.saveSecret(
            String(decoding: try JSONEncoder().encode(secrets), as: UTF8.self),
            service: Self.secretsService, account: Self.secretsAccount
        )
        providers = newProviders
        cachedKeys = apiKeys.filter { id, _ in newProviders.contains(where: { $0.id == id }) }
        secretsLoaded = true
        UserDefaults.standard.set(data, forKey: "ai.providers")
        globalNetwork = newGlobal
        UserDefaults.standard.set(globalData, forKey: "ai.globalNetwork")
        if !choices.contains(where: { $0.id == selectedChoiceID }) {
            selectedChoiceID = choices.first?.id ?? ""
        }
    }

    func apiKey(for providerID: UUID) -> String {
        cachedKeys[providerID] ?? ""
    }

    private static func readSecret(service: String, account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw AIProviderStoreError.keychain(status) }
        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw AIProviderStoreError.invalidSecretData
        }
        return value
    }

    nonisolated static func isAllowedBaseURL(_ value: String) -> Bool {
        let base = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: base),
              let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            return false
        }
        return (scheme == "https" || scheme == "http") && !host.isEmpty
    }

    private static func saveSecret(_ value: String, service: String,
                                   account: String) throws {
        guard !value.isEmpty else {
            let status = deleteSecret(service: service, account: account)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw AIProviderStoreError.keychain(status)
            }
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let update: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw AIProviderStoreError.keychain(updateStatus)
        }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(value.utf8)
        ]
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw AIProviderStoreError.keychain(addStatus) }
    }

    private static func deleteSecret(service: String, account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemDelete(query as CFDictionary)
    }
}
