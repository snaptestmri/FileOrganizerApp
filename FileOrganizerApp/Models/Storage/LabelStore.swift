import CryptoKit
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
    /// Recognises the text the classifier saw without keeping it. Nil when the file had no text.
    let textFingerprint: String?
    /// Random, one per label, so equal texts do not look alike and known texts cannot be looked up.
    let textSalt: String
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
        self.textSalt = Self.newSalt()
        self.textFingerprint = Self.fingerprint(of: meta.contentPreview, salt: textSalt)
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

    /// Reads labels from earlier versions too. Those held the text itself, which becomes a fingerprint here.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recordedAt = try c.decode(Date.self, forKey: .recordedAt)
        kind = try c.decode(Kind.self, forKey: .kind)
        fileName = try c.decode(String.self, forKey: .fileName)
        fileExtension = try c.decode(String.self, forKey: .fileExtension)
        parentFolder = try c.decode(String.self, forKey: .parentFolder)
        detectedIntent = try c.decodeIfPresent(String.self, forKey: .detectedIntent)
        predictedCategory = try c.decode(String.self, forKey: .predictedCategory)
        predictedSubfolder = try c.decode(String.self, forKey: .predictedSubfolder)
        predictedMethod = try c.decode(String.self, forKey: .predictedMethod)
        predictedConfidence = try c.decode(Double.self, forKey: .predictedConfidence)
        correctCategory = try c.decode(String.self, forKey: .correctCategory)
        correctSubfolder = try c.decode(String.self, forKey: .correctSubfolder)
        if let salt = try c.decodeIfPresent(String.self, forKey: .textSalt) {
            textSalt = salt
            textFingerprint = try c.decodeIfPresent(String.self, forKey: .textFingerprint)
        } else {
            let old = try decoder.container(keyedBy: OldKeys.self).decodeIfPresent(String.self, forKey: .contentPreview)
            textSalt = Self.newSalt()
            textFingerprint = Self.fingerprint(of: old, salt: textSalt)
        }
    }

    enum OldKeys: String, CodingKey { case contentPreview }

    /// Is this the text the label was made for? No text matches no text.
    func isAbout(text: String?) -> Bool { textFingerprint == Self.fingerprint(of: text, salt: textSalt) }

    private static func newSalt() -> String { SymmetricKey(size: .bits128).withUnsafeBytes { Data($0).base64EncodedString() } }

    private static func fingerprint(of text: String?, salt: String) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return SHA256.hash(data: Data((salt + text).utf8)).map { String(format: "%02x", $0) }.joined()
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
        try removeStoredText()
        var line = try Self.encoder.encode(label)
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try write(line)
        }
    }

    /// Forget every saved answer.
    func clear() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }

    /// Earlier versions saved up to 500 characters of each file. Rewrites such a file without them.
    private func removeStoredText() throws {
        let oldKey = "\"\(ClassificationLabel.OldKeys.contentPreview.rawValue)\""
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8), text.contains(oldKey) else { return }
        var kept = Data()
        for line in text.split(separator: "\n") {
            if !line.contains(oldKey) {
                kept.append(Data(line.utf8))
            } else if let label = try? Self.decoder.decode(ClassificationLabel.self, from: Data(line.utf8)) {
                kept.append(try Self.encoder.encode(label))
            } else { continue }   // cut off in the middle: of no use, and it may hold text
            kept.append(0x0A)
        }
        try write(kept)
    }

    /// Replaces the file. Only this user can read it.
    private func write(_ data: Data) throws {
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// Current labels: the latest one per file, oldest first. Unreadable lines are skipped.
    func labels() -> [ClassificationLabel] {
        try? removeStoredText()
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        var latest: [String: ClassificationLabel] = [:]
        for line in text.split(separator: "\n") where !line.isEmpty {
            if let label = try? Self.decoder.decode(ClassificationLabel.self, from: Data(line.utf8)) {
                latest[label.key] = label
            }
        }
        return latest.values.sorted { $0.recordedAt < $1.recordedAt }
    }

    /// How often the classifier's answer matched the user's. Labels for files it was not asked about do not count.
    func accuracy() -> (correct: Int, total: Int) {
        let notAsked = [ClassificationMethod.filed.rawValue, ClassificationMethod.user.rawValue]
        let all = labels().filter { !notAsked.contains($0.predictedMethod) }
        return (all.filter(\.wasRight).count, all.count)
    }
}
