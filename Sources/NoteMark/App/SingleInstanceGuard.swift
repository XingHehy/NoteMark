import AppKit
import Darwin
import Foundation

@MainActor
final class SingleInstanceGuard {
    static let shared = SingleInstanceGuard()

    enum Status {
        case primary
        case alreadyRunning
        case lockUnavailable
    }

    let status: Status
    var isPrimary: Bool { status == .primary }
    private let lockFD: Int32

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("NoteMark", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            lockFD = -1
            status = .lockUnavailable
            return
        }

        let path = directory.appendingPathComponent("instance.lock").path
        let fd = path.withCString { open($0, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600) }
        guard fd >= 0 else {
            lockFD = -1
            status = .lockUnavailable
            return
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            lockFD = -1
            status = .alreadyRunning
            return
        }

        // Older NoteMark builds do not acquire the lock. This also handles an
        // already running copy until both installed bundles have been updated.
        let anotherCopyIsRunning = NSRunningApplication.runningApplications(
            withBundleIdentifier: Bundle.main.bundleIdentifier ?? "dev.notemark.app"
        ).contains { $0.processIdentifier != getpid() && !$0.isTerminated }
        if anotherCopyIsRunning {
            _ = flock(fd, LOCK_UN)
            close(fd)
            lockFD = -1
            status = .alreadyRunning
        } else {
            lockFD = fd
            status = .primary
        }
    }
}
