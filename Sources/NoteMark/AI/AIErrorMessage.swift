import Foundation

enum AIErrorMessage {
    static func text(_ error: Error, language: AppLanguage) -> String {
        let key: String
        switch error {
        case AIProviderStoreError.incompleteConfiguration: key = "ai.error.incomplete"
        case AIProviderStoreError.invalidURL, AIClientError.invalidBaseURL: key = "ai.error.baseURL"
        case AIProviderStoreError.invalidNetworkSettings, AIRequestConfigurationError.invalidLimits:
            key = "ai.error.limits"
        case AIProviderStoreError.invalidHeaders, AIRequestConfigurationError.invalidHeaders:
            key = "ai.error.headers"
        case AIProviderStoreError.accessDeclined: key = "ai.error.keychainPostponed"
        case AIProviderStoreError.keychain: key = "ai.error.keychainDenied"
        case AIProviderStoreError.invalidSecretData: key = "ai.error.secretData"
        case AIRequestConfigurationError.missingProxy: key = "ai.error.missingProxy"
        case AIRequestConfigurationError.invalidProxy: key = "ai.error.invalidProxy"
        case AIClientError.noModel: key = "ai.error.noModel"
        case AIClientError.invalidResponse: key = "ai.error.invalidResponse"
        case AIClientError.badGateway(let viaProxy):
            key = viaProxy ? "ai.error.badGatewayProxy" : "ai.error.badGatewayDirect"
        case AttachmentError.unreadable: key = "attachment.error.unreadable"
        case AttachmentError.empty: key = "attachment.error.empty"
        case AttachmentError.tooLarge: key = "attachment.error.tooLarge"
        case AttachmentError.directory: key = "attachment.error.directory"
        default: return error.localizedDescription
        }
        return L10n.tr(key, language: language)
    }
}
