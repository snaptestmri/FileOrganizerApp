import Foundation

/// One correct answer, given by the user in the dry run.
///
/// Corrections ("this should be Finance/Taxes") and confirmations ("this one is right")
/// both become labels. Together they are the ground truth for measuring accuracy, for
/// few-shot examples in the prompt, and later for fine-tuning.
struct ClassificationLabel: Codable, Equatable {
    enum Kind: String, Codable {
        case correction     // user picked a different folder
        case confirmation   // user said the classifier was right
    }

    let recordedAt: Date
    let kind: Kind
    let fileName: String
    let fileExtension: String
    let parentFolder: String
    /// Same text the classifier saw (≤ 500 characters). Stored only on this Mac.
    let contentPreview: String?
    let detectedIntent: String?
    let predictedCategory: String
    let predictedSubfolder: String
    let predictedMethod: String
    let predictedConfidence: Double
    let correctCategory: String
    let correctSubfolder: String

    var wasRight: Bool {
        predictedCategory == correctCategory && predictedSubfolder == correctSubfolder
    }

    /// Identifies the file a label is about; a later label for the same file replaces an earlier one.
    var key: String { "\(parentFolder)/\(fileName)" }

    init(item: PlannedMove, correctCategory: String, correctSubfolder: String, at date: Date = Date()) {
        let predicted = item.predicted ?? item.classification
        let meta = item.metadata
        self.recordedAt = date
        self.fileName = meta.fileName
        self.fileExtension = meta.fileExtension
        self.parentFolder = meta.parentFolder ?? item.source.deletingLastPathComponent().lastPathComponent
        self.contentPreview = meta.contentPreview
        self.detectedIntent = meta.detectedIntent
        self.predictedCategory = predicted.category
        self.predictedSubfolder = predicted.subfolder
        self.predictedMethod = predicted.method.rawValue
        self.predictedConfidence = predicted.confidence
        self.correctCategory = correctCategory
        self.correctSubfolder = correctSubfolder
        self.kind = (predicted.category == correctCategory && predicted.subfolder == correctSubfolder)
            ? .confirmation : .correction
    }
}

/// Append-only JSON Lines file of labels, kept in Application Support on this Mac.
final class LabelStore {

    static let shared = LabelStore()

    let fileURL: URL

    init(fileURL: URL = LabelStore.defaultURL) {
        self.fileURL = fileURL
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FileOrganizerApp", isDirectory: true)
            .appendingPathComponent("labels.jsonl")
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// Append one label. Earlier labels for the same file stay in the file but are superseded.
    func record(_ label: ClassificationLabel) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var line = try Self.encoder.encode(label)
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: fileURL, options: .atomic)
        }
    }

    /// Current labels: the latest one per file, oldest first. Unreadable lines are skipped.
    func labels() -> [ClassificationLabel] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        var latest: [String: ClassificationLabel] = [:]
        for line in text.split(separator: "\n") where !line.isEmpty {
            if let label = try? Self.decoder.decode(ClassificationLabel.self, from: Data(line.utf8)) {
                latest[label.key] = label
            }
        }
        return latest.values.sorted { $0.recordedAt < $1.recordedAt }
    }

    /// How often the classifier's answer matched the user's, over all current labels.
    func accuracy() -> (correct: Int, total: Int) {
        let all = labels()
        return (all.filter(\.wasRight).count, all.count)
    }
}
