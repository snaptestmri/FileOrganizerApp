import Foundation

/// One line of a dry run: what would happen to a file, without touching the disk.
struct DryRunRow: Identifiable {
    enum Action: String, CaseIterable {
        case move = "Move"
        case moveRenamed = "Move (renamed)"
        case alreadyThere = "Skip: identical copy already there"
        case needsReview = "Needs review: low confidence"
        case needsPerson = "Needs review: new name"
        case noChange = "No change: already in place"
        case noRule = "No change: no matching rule"

        var movesFile: Bool { self == .move || self == .moveRenamed }
        /// Waiting for the user, so it stays put.
        var isHeld: Bool { self == .needsReview || self == .needsPerson }
    }

    let id = UUID()
    let fileName: String
    /// Folder the file is in now, relative to the organised folder ("" = top level).
    let currentLocation: String
    /// Folder it would go to, relative to the organised folder.
    let proposedLocation: String
    /// Name it would have there (differs from `fileName` only when renamed to avoid a clash).
    let proposedName: String
    let action: Action
    var category: String? = nil
    var subfolder: String? = nil
    var confidence: Double? = nil
    var method: String? = nil
    var reason: String? = nil
    /// Full path of the file now; links the row back to the file for corrections.
    var sourcePath: String? = nil
    /// True when the user changed the classifier's answer for this file.
    var corrected: Bool = false
    /// Name to ask the user about: is this file about them?
    var suggestedName: String? = nil
}

struct DryRunReport {
    let sourceFolder: URL
    let createdAt: Date
    var rows: [DryRunRow]

    func count(_ action: DryRunRow.Action) -> Int { rows.filter { $0.action == action }.count }
    var moveCount: Int { rows.filter { $0.action.movesFile }.count }

    /// Files held back until the user answers a question about them.
    var reviewCount: Int { rows.filter { $0.action.isHeld }.count }

    static let csvHeader = "File Name,Current Location,Proposed Location,Proposed Name,Action,Category,Subfolder,Confidence,Method,Reason"

    func csv() -> String {
        var out = Self.csvHeader + "\n"
        for r in rows {
            let fields: [String] = [
                r.fileName,
                Self.display(r.currentLocation),
                Self.display(r.proposedLocation),
                r.proposedName,
                r.action.rawValue,
                r.category ?? "",
                r.subfolder ?? "",
                r.confidence.map { String(format: "%.2f", $0) } ?? "",
                r.method ?? "",
                r.reason ?? "",
            ]
            out += fields.map(Self.csvEscape).joined(separator: ",") + "\n"
        }
        return out
    }

    func write(to url: URL) throws {
        try csv().write(to: url, atomically: true, encoding: .utf8)
    }

    var suggestedFileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "DryRun_\(sourceFolder.lastPathComponent)_\(f.string(from: createdAt)).csv"
    }

    /// "" means the top of the organised folder.
    static func display(_ relative: String) -> String {
        relative.isEmpty ? "(top level)" : relative
    }

    static func csvEscape(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Decides, file by file and in run order, what a real run would do.
/// Tracks names claimed earlier in the same run, so two identical files headed for the
/// same folder show one Move and one Skip, exactly as the real run behaves.
struct DryRunPlanner {
    let sourceFolder: URL
    private var claimed: [String: URL] = [:]   // proposed path → source file that will land there

    init(sourceFolder: URL) {
        self.sourceFolder = sourceFolder
    }

    mutating func decide(source: URL, targetFolder: URL) -> (action: DryRunRow.Action, destination: URL) {
        if FileScanning.isSameFolder(source.deletingLastPathComponent(), targetFolder) {
            return (.noChange, source)
        }
        let name = source.lastPathComponent
        let candidate = targetFolder.appendingPathComponent(name)
        let key = Self.key(candidate)

        if let earlier = claimed[key] {
            if FileScanning.sameContent(source, earlier) { return (.alreadyThere, candidate) }
            let renamed = Self.renamed(name, in: targetFolder)
            claimed[Self.key(renamed)] = source
            return (.moveRenamed, renamed)
        }

        switch FileScanning.placement(of: source, in: targetFolder) {
        case .identicalExists(let existing):
            return (.alreadyThere, existing)
        case .moveTo(let url):
            claimed[Self.key(url)] = source
            return (url.lastPathComponent == name ? .move : .moveRenamed, url)
        }
    }

    /// Path of `url`'s folder relative to the organised folder ("" for the top level).
    func relativeFolder(of url: URL) -> String {
        let root = Self.key(sourceFolder)
        let path = Self.key(url)
        guard path.hasPrefix(root) else { return path }
        return String(path.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func renamed(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        return folder.appendingPathComponent(ext.isEmpty ? "\(base)_\(stamp)" : "\(base)_\(stamp).\(ext)")
    }
}
