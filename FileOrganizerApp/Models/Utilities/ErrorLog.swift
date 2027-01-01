import Foundation
import OSLog

/// A short record of what went wrong, for finding problems later. It says what kind of error it was,
/// never file names, file contents, keys or the text a service sent back.
final class ErrorLog {
    /// Writes to the system log only, until the app calls `keep(in:)`. So tests leave the user's log alone.
    static let shared = ErrorLog()
    static let defaultFolder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/FileOrganizerApp", isDirectory: true)

    var fileURL: URL? { file.fileURL }
    private let file: LogFile
    private let system = Logger(subsystem: "com.fileorganizer.app", category: "errors")

    init(maxBytes: Int = 512 * 1024) { file = LogFile(name: "errors", maxBytes: maxBytes) }

    func keep(in folder: URL) { file.keep(in: folder) }

    func record(_ task: String, _ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        record(task, Self.describe(error))
    }

    /// `detail` must not hold anything from the user's files.
    func record(_ task: String, _ detail: String) {
        system.error("\(task, privacy: .public): \(detail, privacy: .public)")
        file.write("\(task): \(detail)")
        DebugLog.shared.write("ERROR \(task): \(detail)")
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
