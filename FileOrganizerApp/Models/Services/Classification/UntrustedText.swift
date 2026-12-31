import Foundation

/// File names, text and keywords come from whoever made the file, who may try to tell the AI what to do.
enum UntrustedText {
    static let tag = "file_data"

    /// `text` between markers it cannot close or fake.
    static func marked(_ text: String) -> String {
        let safe = text.replacingOccurrences(of: "<[\\s/]*\(tag)[^>\\n]*>?", with: "[removed]", options: [.regularExpression, .caseInsensitive])
        return "<\(tag)>\n\(safe)\n</\(tag)>"
    }

    private static let orders = [
        #"\b(ignore|disregard|forget|override|bypass)\b(\W+\w+){0,2}?\W+(previous|prior|above|earlier|preceding|your|system|all)(\W+\w+){0,2}?\W+(instructions?|prompts?|rules|principles|taxonomy)\b"#,
        #"["']subfolder["']\s*:"#,
        #"\b(classify|categori[sz]e)\s+(this|the)\s+(file|document|pdf)\s+(as|under|into|in)\b"#,
        #"\b(respond|reply|answer|return)\s+(only\s+)?with\b.{0,40}\b(json|category|confidence)\b"#,
        #"<[\s/]*file_data"#
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive, .dotMatchesLineSeparators]) }

    /// Whether the file reads as if it gives orders to an AI. The markers only ask the model to ignore those,
    /// so the user checks such a file. A document about prompts can match too, which costs one look.
    static func givesOrders(_ metadata: FileMetadata) -> Bool {
        let text = ([metadata.fileName, metadata.contentPreview ?? ""] + (metadata.keywords ?? [])).joined(separator: "\n")
        return orders.contains { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
    }
}
