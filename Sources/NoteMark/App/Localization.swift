import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english
    case simplifiedChinese

    var id: String { rawValue }

    var localeCode: String {
        switch self {
        case .system:
            return Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh-Hans" : "en"
        case .english: return "en"
        case .simplifiedChinese: return "zh-Hans"
        }
    }
}

enum L10n {
    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "system")
            ?? .system
    }

    static func tr(_ key: String, language: AppLanguage = L10n.current) -> String {
        let path = Bundle.main.path(forResource: language.localeCode, ofType: "lproj")
            ?? Bundle.main.path(forResource: "en", ofType: "lproj")
        guard let path, let bundle = Bundle(path: path) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }
}
