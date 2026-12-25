import Darwin
import Foundation

/// Plain-text log of the device probe.
///
/// The apps and their extensions append to one file per device, kept in the app group. Every line goes out in a
/// single append, so several processes can write at the same time. Nothing here reaches the system log. Callers
/// must not pass push tokens or heart rate values, because testers share this file.
public struct ProbeLog: Sendable {
    public enum Area: String, Sendable {
        case app, workout, haptics, network, wake, health, push, location
    }

    /// The log of this device.
    public static let shared = ProbeLog(directory: sharedDirectory, source: processName)

    public let fileURL: URL
    private let source: String

    init(directory: URL, source: String) {
        fileURL = directory.appending(path: Self.fileName)
        self.source = source
        // Readable while the device is locked, because that is one of the things to measure.
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        // The log contains activity ring values, and health data must not end up in an iCloud backup.
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    public func write(_ area: Area, _ message: String, at date: Date = .now) {
        let line = "\(date.formatted(Self.timeStyle)) \(source) \(area.rawValue) \(message)\n"
        let descriptor = open(fileURL.path(percentEncoded: false), O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        Data(line.utf8).withUnsafeBytes { bytes in
            _ = Darwin.write(descriptor, bytes.baseAddress, bytes.count)
        }
    }

    /// Versions and hardware, needed to compare the results of different devices.
    public func writeDeviceInfo() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        write(.app, "launch app=\(version)(\(build)) model=\(Self.hardwareModel) os=\(system)")
    }

    public func text() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: Details

    #if os(watchOS)
    static let fileName = "couple-probe-watch.txt"
    #else
    static let fileName = "couple-probe-iphone.txt"
    #endif

    /// UTC with milliseconds, so that the logs of two devices can be compared and do not tell a time zone.
    private static let timeStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static var sharedDirectory: URL {
        let container = AppIdentifiers.appGroup.flatMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
        return (container ?? .applicationSupportDirectory).appending(path: "Probe", directoryHint: .isDirectory)
    }

    /// Name of the target, for example `CoupleWatchNotify`.
    private static var processName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName
    }

    private static var hardwareModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

extension Error {
    /// Domain and code only. Descriptions are localized and can contain URLs.
    public var probeDescription: String {
        let error = self as NSError
        return "\(error.domain)#\(error.code)"
    }
}

extension TimeInterval {
    /// Seconds with one decimal for the log.
    public var probeSeconds: String {
        formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
}
