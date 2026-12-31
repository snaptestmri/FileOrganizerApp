import Foundation
import OSLog

/// A short record of what went wrong, for finding problems later. It says what kind of error it was,
/// never file names, file contents, keys or the text a service sent back.
final class ErrorLog {
    /// Writes to the system log only, until the app calls `keep(in:)`. So tests leave the user's log alone.
    static let shared = ErrorLog()
    static let defaultFolder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/FileOrganizerApp", isDirectory: true)

    private(set) var fileURL: URL?
    private let maxBytes: Int
    private let queue = DispatchQueue(label: "ErrorLog")
    private let system = Logger(subsystem: "com.fileorganizer.app", category: "errors")

    /// When the file is larger than `maxBytes`, it becomes `errors.old.log` and a new one starts.
    init(maxBytes: Int = 512 * 1024) { self.maxBytes = maxBytes }

    func keep(in folder: URL) {
        queue.sync { fileURL = folder.appendingPathComponent("errors.log") }
    }

    func record(_ task: String, _ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        record(task, Self.describe(error))
    }

    /// `detail` must not hold anything from the user's files.
    func record(_ task: String, _ detail: String) {
        system.error("\(task, privacy: .public): \(detail, privacy: .public)")
        queue.sync {
            guard let fileURL else { return }
            let line = Data("\(Date().ISO8601Format())  \(task): \(detail)\n".utf8)
            let fm = FileManager.default
            try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = try? fm.attributesOfItem(atPath: fileURL.path)[.size] as? Int, size > maxBytes {
                let old = fileURL.deletingLastPathComponent().appendingPathComponent("errors.old.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: fileURL, to: old)
            }
            if !fm.fileExists(atPath: fileURL.path) {
                fm.createFile(atPath: fileURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        }
    }

    /// The kind of error only. Descriptions can name files or quote a service's answer.
    static func describe(_ error: Error) -> String {
        switch error {
        case let error as LLMServiceError:
            return "\(error.kind)" + (error.statusCode.map { ", HTTP \($0)" } ?? "")
        case ClassificationError.apiError: return "service error"
        case ClassificationError.parseError: return "answer could not be read"
        case ClassificationError.unknownFolder: return "answer named a folder that does not exist"
        case ClassificationError.unavailable: return "service not available"
        default:
            let error = error as NSError
            let cause = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { ", caused by \($0.domain) \($0.code)" } ?? ""
            return "\(error.domain) \(error.code)\(cause)"
        }
    }
}
