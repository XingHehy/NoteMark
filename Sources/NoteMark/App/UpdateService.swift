import Foundation

@MainActor
final class UpdateService: ObservableObject {
    static let shared = UpdateService()

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: URL

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let body: String?
        let htmlURL: URL
        let assets: [Asset]
        let draft: Bool
        let prerelease: Bool

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case htmlURL = "html_url"
            case assets
            case draft, prerelease
        }

        var version: String { String(tagName.drop(while: { $0 == "v" || $0 == "V" })) }

        var downloadURL: URL? {
            assets.first {
                $0.name.hasPrefix("NoteMark-") && $0.name.hasSuffix("-macOS.zip")
                    && $0.browserDownloadURL.scheme == "https"
                    && $0.browserDownloadURL.host == "github.com"
                    && $0.browserDownloadURL.path.hasPrefix(
                        "/XingHehy/NoteMark/releases/download/"
                    )
            }?.browserDownloadURL
        }
    }

    @Published private(set) var latestRelease: Release?
    @Published private(set) var isChecking = false
    @Published private(set) var hasChecked = false
    @Published private(set) var lastCheckFailed = false

    private static let latestURL = URL(
        string: "https://api.github.com/repos/XingHehy/NoteMark/releases/latest"
    )!

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    var availableRelease: Release? {
        guard let latestRelease, !latestRelease.draft, !latestRelease.prerelease,
              Self.isNewer(latestRelease.version, than: currentVersion) else { return nil }
        return latestRelease
    }

    func checkForUpdates() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false; hasChecked = true }

        var request = URLRequest(url: Self.latestURL,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NoteMark/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  response.statusCode == 200 else {
                lastCheckFailed = true
                return
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            guard release.htmlURL.scheme == "https",
                  release.htmlURL.host == "github.com",
                  release.htmlURL.path.hasPrefix("/XingHehy/NoteMark/releases/tag/") else {
                lastCheckFailed = true
                return
            }
            latestRelease = release
            lastCheckFailed = false
        } catch {
            lastCheckFailed = true
        }
    }

    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        func components(_ version: String) -> [Int]? {
            let core = version.split(separator: "-", maxSplits: 1)[0]
            let parts = core.split(separator: ".", omittingEmptySubsequences: false)
            guard !parts.isEmpty, parts.count <= 4 else { return nil }
            let values = parts.compactMap { Int($0) }
            return values.count == parts.count ? values : nil
        }
        guard let candidateParts = components(candidate),
              let installedParts = components(installed) else { return false }
        for index in 0..<max(candidateParts.count, installedParts.count) {
            let next = index < candidateParts.count ? candidateParts[index] : 0
            let current = index < installedParts.count ? installedParts[index] : 0
            if next != current { return next > current }
        }
        return false
    }
}
