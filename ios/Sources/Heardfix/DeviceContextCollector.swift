import Foundation
import HeardfixCore
#if canImport(UIKit)
import UIKit
#endif

/// What the device and the app are, read when the form opens, as the Flutter
/// plugin reads them through package_info_plus and device_info_plus.
enum DeviceContextCollector {
    private static let bytesPerMebibyte: UInt64 = 1024 * 1024
    private static let percent: Float = 100

    static func collect(installationId: String, locale: String, startedAt: Date, timeZone: TimeZone) -> DeviceContext {
        let bundle = Bundle.main
        let fileSystem = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        return DeviceContext(
            appVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            buildNumber: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            platform: "ios",
            osVersion: osVersion(),
            deviceModel: deviceModel(),
            locale: locale,
            installationId: installationId,
            batteryPercent: batteryPercent(),
            freeRamMb: freeMemoryMebibytes(),
            totalRamMb: Int(ProcessInfo.processInfo.physicalMemory / bytesPerMebibyte),
            freeDiskMb: mebibytes(fileSystem?[.systemFreeSize]),
            totalDiskMb: mebibytes(fileSystem?[.systemSize]),
            installedAt: installDate().map { IsoTime.offsetString($0, timeZone: timeZone) },
            updatedAt: updateDate(of: bundle).map { IsoTime.offsetString($0, timeZone: timeZone) },
            startedAt: IsoTime.offsetString(startedAt, timeZone: timeZone)
        )
    }

    /// The marketing name, e.g. `iPhone 15`, or the machine identifier of a
    /// device newer than the table.
    static func deviceModel() -> String {
        let identifier = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machineIdentifier()
        return DeviceModels.names[identifier] ?? identifier
    }

    private static func machineIdentifier() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func osVersion() -> String {
        #if canImport(UIKit)
        return MainThread.run { "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)" }
        #else
        return ProcessInfo.processInfo.operatingSystemVersionString
        #endif
    }

    /// Nil on a simulator, or when iOS does not know: a report is never lost
    /// for want of a battery level.
    private static func batteryPercent() -> Int? {
        #if canImport(UIKit)
        return MainThread.run {
            let device = UIDevice.current
            let wasMonitoring = device.isBatteryMonitoringEnabled
            device.isBatteryMonitoringEnabled = true
            defer { device.isBatteryMonitoringEnabled = wasMonitoring }
            let level = device.batteryLevel
            return level < 0 ? nil : Int((level * percent).rounded())
        }
        #else
        return nil
        #endif
    }

    /// The free pages of the device, as device_info_plus counts them.
    private static func freeMemoryMebibytes() -> Int? {
        let host = mach_host_self()
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        var statistics = vm_statistics_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_VM_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(UInt64(statistics.free_count) * UInt64(pageSize) / bytesPerMebibyte)
    }

    private static func mebibytes(_ bytes: Any?) -> Int? {
        (bytes as? NSNumber).map { Int($0.uint64Value / bytesPerMebibyte) }
    }

    /// The Documents folder appears at install.
    private static func installDate() -> Date? {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).last
        return (try? documents?.resourceValues(forKeys: [.creationDateKey]))?.creationDate
    }

    /// The app bundle changes at each update.
    private static func updateDate(of bundle: Bundle) -> Date? {
        (try? bundle.bundleURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}

/// Runs UIKit code on the main thread, from whichever thread asks.
enum MainThread {
    static func run<Result: Sendable>(_ body: @MainActor () -> Result) -> Result {
        if Thread.isMainThread { return MainActor.assumeIsolated(body) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
    }
}
