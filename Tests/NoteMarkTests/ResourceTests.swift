import Foundation
import Testing

struct ResourceTests {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")

    @Test func localizedKeysMatchAcrossDeclaredLanguages() throws {
        let info = try propertyList("Info.plist")
        let languages = try #require(info["CFBundleLocalizations"] as? [String])
        let base = try #require(info["CFBundleDevelopmentRegion"] as? String)
        #expect(languages.contains(base))
        let keys = try localizedKeys(base)
        #expect(!keys.isEmpty)
        for language in languages where language != base {
            let translated = try localizedKeys(language)
            #expect(keys == translated, "Mismatched keys for \(language)")
        }
    }

    private func localizedKeys(_ language: String) throws -> Set<String> {
        let strings = try propertyList("\(language).lproj/Localizable.strings")
        return Set(strings.keys)
    }

    private func propertyList(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: resources.appendingPathComponent(path))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(plist as? [String: Any])
    }
}
