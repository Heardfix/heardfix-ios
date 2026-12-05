import Foundation
import HeardfixCore

/// Where the iOS SDK keeps its state: `heardfix/` of the application support
/// directory, the folder of the Flutter plugin, kept out of the backup of the
/// device since a queued report holds health data. See "Stored on the device"
/// in the appendix of the contract.
final class HeardfixFiles: @unchecked Sendable {
    /// What the Flutter plugin 0.4 kept in the shared preferences, read once
    /// then erased: the backup would restore it on another iPhone otherwise.
    static let legacyInstallationIdKey = "flutter.heardfix.installation_id"
    static let legacyShakeEnabledKey = "flutter.heardfix.shake_enabled"
    static let shakeEnabledKey = "heardfix.shake_enabled"
    private static let installationIdFileName = "installation_id"

    let directory: URL
    private let defaults: UserDefaults
    private let lock = NSLock()

    /// The files of the app: `Library/Application Support/heardfix/`.
    static func ofTheApp() throws -> HeardfixFiles {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try HeardfixFiles(supportDirectory: support, defaults: .standard)
    }

    /// Creates the folder if needed, and keeps it out of the backup at each
    /// start: a restore, or an app that copied it, may have lost the flag.
    init(supportDirectory: URL, defaults: UserDefaults) throws {
        directory = supportDirectory.appendingPathComponent("heardfix", isDirectory: true)
        self.defaults = defaults
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = directory
        try folder.setResourceValues(values)
    }

    var queueDirectory: URL { directory.appendingPathComponent("queue", isDirectory: true) }

    var sentReportsFile: URL { directory.appendingPathComponent("sent_reports.json") }

    var isExcludedFromBackup: Bool {
        var folder = directory
        folder.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
        return (try? folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true
    }

    /// The UUID v4 of this installation, the `user.id` of Sentry and the key of
    /// the rate limits of the back office. Created on first call, or taken
    /// over from the Flutter plugin.
    func installationId() throws -> String {
        try withLock {
            let file = directory.appendingPathComponent(Self.installationIdFileName)
            if let stored = try? String(contentsOf: file, encoding: .utf8), UUID(uuidString: stored.trimmed) != nil {
                defaults.removeObject(forKey: Self.legacyInstallationIdKey)
                return stored.trimmed
            }
            let legacy = defaults.string(forKey: Self.legacyInstallationIdKey).map(\.trimmed).flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
            let installationId = legacy ?? UUID().uuidString.lowercased()
            try Data(installationId.utf8).write(to: file, options: .atomic)
            defaults.removeObject(forKey: Self.legacyInstallationIdKey)
            return installationId
        }
    }

    /// The setting of shake to report, on when the user never changed it.
    var shakeEnabled: Bool {
        withLock {
            if let enabled = defaults.object(forKey: Self.shakeEnabledKey) as? Bool { return enabled }
            guard let legacy = defaults.object(forKey: Self.legacyShakeEnabledKey) as? Bool else { return true }
            defaults.set(legacy, forKey: Self.shakeEnabledKey)
            defaults.removeObject(forKey: Self.legacyShakeEnabledKey)
            return legacy
        }
    }

    func saveShakeEnabled(_ enabled: Bool) {
        withLock { defaults.set(enabled, forKey: Self.shakeEnabledKey) }
    }

    private func withLock<Result>(_ body: () throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
