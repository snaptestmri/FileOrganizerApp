import Foundation

enum FolderChoice: String, Codable, CaseIterable {
    case keepTogether, sortIndividually, leaveInPlace

    var title: String {
        switch self {
        case .keepTogether: return "Keep together"
        case .sortIndividually: return "Sort individually"
        case .leaveInPlace: return "Leave in place"
        }
    }
}

/// What the user decided about one folder in the dry run.
struct FolderDecision: Codable, Equatable {
    /// The organized folder, and the folder's path within it. Together they identify the folder.
    let root: String
    let path: String
    /// Nil when the user has only separated the folder from its numbered set, or the choice was cleared.
    var choice: FolderChoice?
    /// True when this folder must not be grouped with its numbered siblings.
    var separate = false
    var category: String?
    var subfolder: String?
    /// What the theme test had said, for measuring how good it is.
    var testedAs: ThemeResult.Verdict?
    var recordedAt = Date()
}

/// Append-only JSON Lines file of folder decisions, kept in Application Support on this Mac.
final class FolderDecisionStore {

    static let shared = FolderDecisionStore(
        fileURL: LabelStore.defaultURL.deletingLastPathComponent().appendingPathComponent("folder-decisions.jsonl"))

    let fileURL: URL

    init(fileURL: URL) { self.fileURL = fileURL }

    static func key(for root: URL) -> String { root.standardizedFileURL.resolvingSymlinksInPath().path }

    func record(_ decisions: [FolderDecision]) throws {
        guard !decisions.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        for decision in decisions {
            data.append(try encoder.encode(decision))
            data.append(0x0A)
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try data.write(to: fileURL, options: .atomic)
            return
        }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// The latest decision for each folder under `root`, by path. Unreadable lines are skipped.
    func decisions(for root: URL) -> [String: FolderDecision] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let key = Self.key(for: root)
        var latest: [String: FolderDecision] = [:]
        for line in data.split(separator: 0x0A) {
            if let decision = try? decoder.decode(FolderDecision.self, from: Data(line)), decision.root == key {
                latest[decision.path] = decision
            }
        }
        return latest.filter { $0.value.choice != nil || $0.value.separate }
    }

    /// Forget folders that are gone, so a new folder with the same name is tested afresh.
    func forgetMissingFolders(in root: URL) throws {
        let gone = decisions(for: root).values.filter {
            !FileManager.default.fileExists(atPath: root.appendingPathComponent($0.path).path)
        }
        try record(gone.map { FolderDecision(root: $0.root, path: $0.path) })
    }
}
