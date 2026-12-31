import Foundation

/// A text file in the log folder that only the user can read. When it is larger than `maxBytes`,
/// `name.log` becomes `name.old.log` and a new one starts.
final class LogFile {
    private let name: String
    private let maxBytes: Int
    private let queue = DispatchQueue(label: "LogFile")
    private var url: URL?

    init(name: String, maxBytes: Int) {
        self.name = name
        self.maxBytes = maxBytes
    }

    /// Nil, and nothing is written, until `keep(in:)`.
    var fileURL: URL? { queue.sync { url } }

    func keep(in folder: URL?) {
        queue.sync { url = folder?.appendingPathComponent("\(name).log") }
    }

    func write(_ text: String) {
        queue.sync {
            guard let url else { return }
            let time = Date().ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            let line = Data("\(time)  \(text)\n".utf8)
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = try? fm.attributesOfItem(atPath: url.path)[.size] as? Int, size > maxBytes {
                let old = url.deletingLastPathComponent().appendingPathComponent("\(name).old.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) {
                fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        }
    }
}
