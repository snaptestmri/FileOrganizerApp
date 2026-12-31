import Foundation

/// The steps of each run, for finding out why something went the way it did. Off until the user turns it on.
///
/// The user may share this file, so nothing written here may hold a file, folder or person's name, a path,
/// text from a file, a prompt, an answer's reasoning or a key. Items are called by number.
final class DebugLog {
    static let shared = DebugLog()
    static let settingKey = "debug_logging"

    /// The item the current task works on, such as "item 12". It is put in front of each line.
    @TaskLocal static var item: String?

    private let file: LogFile

    init(maxBytes: Int = 5 * 1024 * 1024) { file = LogFile(name: "debug", maxBytes: maxBytes) }

    var isOn: Bool { file.fileURL != nil }

    func turnOn(in folder: URL) {
        guard !isOn else { return }
        file.keep(in: folder)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        write("Debug logging on. App \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    func turnOff() {
        write("Debug logging off")
        file.keep(in: nil)
    }

    /// `text` is worked out only when the log is on.
    func write(_ text: @autoclosure () -> String) {
        guard isOn else { return }
        file.write((Self.item.map { "\($0): " } ?? "") + text())
    }

    static func seconds(since start: Date) -> String { String(format: "%.2f s", Date().timeIntervalSince(start)) }
}
