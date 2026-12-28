import Foundation

/// The user's saved labels, used to classify new files.
///
/// - The same file seen again gets the user's answer directly, with any engine.
/// - Similar files are shown to the LLM as examples, only when `shareWithLLM` is set.
struct PastAnswers {
    /// Current labels, oldest first (as returned by `LabelStore.labels()`).
    private let labels: [ClassificationLabel]
    /// Labels hold file names from earlier runs, so set this only for an LLM on this Mac.
    let shareWithLLM: Bool

    static let none = PastAnswers(labels: [], shareWithLLM: false)

    init(labels: [ClassificationLabel], shareWithLLM: Bool) {
        // A folder may have left the taxonomy since the label was saved.
        self.labels = labels.filter {
            ClassificationSchema.allows(category: $0.correctCategory, subfolder: $0.correctSubfolder)
        }
        self.shareWithLLM = shareWithLLM
    }

    /// The user's latest answer for this same file, if there is one.
    ///
    /// Names like "scan.pdf" get reused, so the text must match too. Without any text, the file
    /// must still be in the folder it was labelled in, or the one the answer sent it to.
    func answer(for metadata: FileMetadata) -> ClassificationLabel? {
        labels.last { label in
            guard label.fileName == metadata.fileName,
                  label.contentPreview == metadata.contentPreview else { return false }
            if let text = label.contentPreview, !text.isEmpty { return true }
            return metadata.parentFolder == label.parentFolder
                || metadata.parentFolder == label.correctSubfolder
        }
    }

    /// Labels for files like this one, best match first. Empty unless `shareWithLLM`.
    func examples(for metadata: FileMetadata, limit: Int = 5) -> [ClassificationLabel] {
        guard shareWithLLM else { return [] }
        let words = Self.words(in: metadata.fileName)
        let scored: [(label: ClassificationLabel, score: Int, order: Int)] = labels.enumerated().compactMap { order, label in
            var score = 2 * words.intersection(Self.words(in: label.fileName)).count
            if let intent = metadata.detectedIntent, intent == label.detectedIntent { score += 2 }
            guard score > 0 else { return nil }
            // Corrections teach more than confirmations.
            if label.kind == .correction { score += 1 }
            return (label, score, order)
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.order > $1.order }
            .prefix(limit)
            .map(\.label)
    }

    /// Lowercase words of 3+ letters in a file name, without its extension.
    static func words(in fileName: String) -> Set<String> {
        let base = (fileName as NSString).deletingPathExtension.lowercased()
        return Set(base.split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 && !commonWords.contains($0) })
    }

    private static let commonWords: Set<String> = [
        "the", "and", "for", "with", "from", "your", "copy", "final", "draft", "new", "img", "pxl", "doc", "scan",
        "file", "document", "screenshot", "untitled", "version"
    ]
}
