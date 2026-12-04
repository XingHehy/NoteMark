import AppKit
import CryptoKit
import Foundation

@MainActor
final class UpdateService: ObservableObject {
    static let shared = UpdateService()

    enum InstallState: Equatable {
        case idle
        case downloading(progress: Double?)
        case verifying
        case installing
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .downloading, .verifying, .installing: true
            case .idle, .failed: false
            }
        }
    }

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

        var downloadAsset: Asset? {
            assets.first {
                $0.name.hasPrefix("NoteMark-") && $0.name.hasSuffix("-macOS.zip")
                    && Self.isTrustedDownloadURL($0.browserDownloadURL)
            }
        }

        var downloadURL: URL? {
            downloadAsset?.browserDownloadURL
        }

        var checksumURL: URL? {
            guard let zipName = downloadAsset?.name else { return nil }
            return assets.first {
                $0.name == "\(zipName).sha256"
                    && Self.isTrustedDownloadURL($0.browserDownloadURL)
            }?.browserDownloadURL
        }

        private static func isTrustedDownloadURL(_ url: URL) -> Bool {
            url.scheme == "https"
                && url.host == "github.com"
                && url.path.hasPrefix("/XingHehy/NoteMark/releases/download/")
        }
    }

    @Published private(set) var latestRelease: Release?
    @Published private(set) var isChecking = false
    @Published private(set) var hasChecked = false
    @Published private(set) var lastCheckFailed = false
    @Published private(set) var installState: InstallState = .idle

    private var installTask: Task<Void, Never>?
    private var activeDownloadTask: URLSessionDownloadTask?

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

    func startUpdate(for release: Release) {
        guard !installState.isBusy else { return }
        guard let downloadURL = release.downloadURL else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }
        installState = .downloading(progress: nil)
        installTask = Task { [weak self] in
            await self?.performUpdate(release: release, downloadURL: downloadURL)
        }
    }

    func cancelUpdate() {
        guard case .downloading = installState else { return }
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        installTask?.cancel()
        installTask = nil
        installState = .idle
    }

    static func targetAppURL(bundleURL: URL = Bundle.main.bundleURL) -> URL {
        if bundleURL.pathExtension == "app", !bundleURL.path.contains("/AppTranslocation/") {
            return bundleURL
        }
        return URL(fileURLWithPath: "/Applications/NoteMark.app")
    }

    private func performUpdate(release: Release, downloadURL: URL) async {
        let targetApp = Self.targetAppURL()
        let parentDirectory = targetApp.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDirectory.path) else {
            installState = .failed(UpdateInstallError.targetNotWritable(parentDirectory.path).localizedDescription)
            installTask = nil
            return
        }

        let stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NoteMark-Update-\(UUID().uuidString)", isDirectory: true)
        var handoffStarted = false
        defer {
            activeDownloadTask = nil
            installTask = nil
            if !handoffStarted {
                try? FileManager.default.removeItem(at: stagingDirectory)
            }
        }

        do {
            try FileManager.default.createDirectory(at: stagingDirectory,
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let zipURL = stagingDirectory.appendingPathComponent("update.zip")
            try await downloadArchive(from: downloadURL, to: zipURL)
            try Task.checkCancellation()

            installState = .verifying
            let expectedChecksum = try await fetchChecksum(from: release.checksumURL)
            try Task.checkCancellation()

            let expectedBundleID = Bundle.main.bundleIdentifier ?? "dev.notemark.app"
            let extractedApp = try await Task.detached(priority: .userInitiated) {
                try Self.verifyAndExtract(
                    zipURL: zipURL,
                    stagingDirectory: stagingDirectory,
                    expectedChecksum: expectedChecksum,
                    expectedBundleID: expectedBundleID
                )
            }.value
            try Task.checkCancellation()

            installState = .installing
            try Self.launchInstallerAndTerminate(
                extractedApp: extractedApp,
                targetApp: targetApp,
                stagingDirectory: stagingDirectory
            )
            handoffStarted = true
        } catch is CancellationError {
            installState = .idle
        } catch {
            installState = .failed(error.localizedDescription)
        }
    }

    private func downloadArchive(from url: URL, to destination: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let delegate = UpdateDownloadDelegate(
                destination: destination,
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, case .downloading = self.installState else { return }
                        self.installState = .downloading(progress: progress)
                    }
                },
                completion: { result in
                    continuation.resume(with: result)
                }
            )
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            delegate.session = session
            var request = URLRequest(url: url,
                                     cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 120)
            request.setValue("NoteMark/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: request)
            activeDownloadTask = task
            task.resume()
        }
    }

    private func fetchChecksum(from url: URL?) async throws -> String? {
        guard let url else { return nil }
        var request = URLRequest(url: url,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        request.setValue("NoteMark/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateInstallError.checksumUnavailable
        }
        guard let text = String(data: data, encoding: .utf8),
              let token = text.split(whereSeparator: { $0.isWhitespace }).first,
              token.count == 64,
              token.allSatisfy({ $0.isHexDigit }) else {
            throw UpdateInstallError.checksumUnavailable
        }
        return token.lowercased()
    }

    private nonisolated static func verifyAndExtract(
        zipURL: URL,
        stagingDirectory: URL,
        expectedChecksum: String?,
        expectedBundleID: String
    ) throws -> URL {
        if let expectedChecksum {
            let data = try Data(contentsOf: zipURL, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == expectedChecksum else {
                throw UpdateInstallError.checksumMismatch
            }
        }

        let extractDirectory = stagingDirectory.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDirectory, withIntermediateDirectories: true)
        let unzip = try runProcess("/usr/bin/ditto", arguments: ["-xk", zipURL.path, extractDirectory.path])
        guard unzip == 0 else {
            throw UpdateInstallError.extractionFailed
        }

        let extractedApp = extractDirectory.appendingPathComponent("NoteMark.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: extractedApp.path),
              Bundle(url: extractedApp)?.bundleIdentifier == expectedBundleID,
              FileManager.default.isExecutableFile(
                atPath: extractedApp.appendingPathComponent("Contents/MacOS/NoteMark").path
              ) else {
            throw UpdateInstallError.invalidBundle
        }

        let verify = try runProcess("/usr/bin/codesign",
                                    arguments: ["--verify", "--deep", "--strict", extractedApp.path])
        guard verify == 0 else {
            throw UpdateInstallError.invalidSignature
        }
        return extractedApp
    }

    private nonisolated static func runProcess(_ launchPath: String, arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private static func launchInstallerAndTerminate(
        extractedApp: URL,
        targetApp: URL,
        stagingDirectory: URL
    ) throws {
        let script = """
        old_pid="$1"
        new_app="$2"
        target_app="$3"
        staging_dir="$4"
        backup_app="${staging_dir}/PreviousNoteMark.app"

        i=0
        while kill -0 "$old_pid" 2>/dev/null && [ "$i" -lt 75 ]; do
            sleep 0.2
            i=$((i + 1))
        done

        if kill -0 "$old_pid" 2>/dev/null; then
            rm -rf "$staging_dir"
            exit 1
        fi

        if [ -e "$target_app" ]; then
            mv "$target_app" "$backup_app" || exit 1
        fi

        if mv "$new_app" "$target_app" 2>/dev/null || ditto "$new_app" "$target_app"; then
            rm -rf "$staging_dir"
            open "$target_app"
        else
            if [ -e "$backup_app" ] && [ ! -e "$target_app" ]; then
                mv "$backup_app" "$target_app"
            fi
            exit 1
        fi
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", script, "notemark-updater",
            String(ProcessInfo.processInfo.processIdentifier),
            extractedApp.path,
            targetApp.path,
            stagingDirectory.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        NSApplication.shared.terminate(nil)
    }
}

private enum UpdateInstallError: LocalizedError {
    case targetNotWritable(String)
    case downloadFailed(Int?)
    case checksumUnavailable
    case checksumMismatch
    case extractionFailed
    case invalidBundle
    case invalidSignature

    var errorDescription: String? {
        switch self {
        case .targetNotWritable(let path):
            "Cannot write to \(path). Move NoteMark to Applications or update manually."
        case .downloadFailed(let status):
            status.map { "Download failed (HTTP \($0))." } ?? "Download failed."
        case .checksumUnavailable:
            "Could not verify the update checksum."
        case .checksumMismatch:
            "Downloaded archive failed SHA-256 verification."
        case .extractionFailed:
            "Could not extract the downloaded update archive."
        case .invalidBundle:
            "Downloaded archive does not contain a valid NoteMark.app."
        case .invalidSignature:
            "Downloaded NoteMark.app failed code signature verification."
        }
    }
}

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double?) -> Void
    private let lock = NSLock()
    private var continuation: ((Result<Void, Error>) -> Void)?
    weak var session: URLSession?

    init(
        destination: URL,
        onProgress: @escaping @Sendable (Double?) -> Void,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        self.destination = destination
        self.onProgress = onProgress
        self.continuation = completion
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        let callback = continuation
        continuation = nil
        let activeSession = session
        session = nil
        lock.unlock()
        activeSession?.finishTasksAndInvalidate()
        callback?(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let progress = totalBytesExpectedToWrite > 0
            ? min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
            : nil
        onProgress(progress)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(UpdateInstallError.downloadFailed(http.statusCode)))
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }
}
