import Foundation

/// Finds whole words and names in file names and text.
enum PhraseMatch {

    /// Is `phrase` in `text` as whole words? Ignores case, and treats spaces and `_ - . ,`
    /// between words as the same: "jon paul" matches "Jon-Paul", "jon_paul" and "JonPaul".
    ///
    /// Digits and capitals end a word, so "Jon" is found in "JonPaul" and "jon2024"
    /// but not in "jonquil", and "ny" is not found in "company".
    static func contains(_ phrase: String, in text: String) -> Bool {
        let words = phrase.split { separators.contains($0) }.map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return false }
        let pattern = words.joined(separator: #"[\s_\-.,]*"#)
        var from = text.startIndex
        while from < text.endIndex,
              let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
            if isWordBoundary(match.lowerBound, in: text) && isWordBoundary(match.upperBound, in: text) { return true }
            from = text.index(after: match.lowerBound)
        }
        return false
    }

    /// Is any of `keywords` in `text` as whole words? Like `contains`, but a plural "s" is allowed and
    /// a number is not cut out of a longer one: "invoice" matches "Invoices", "1040" does not match "110405".
    static func containsAny(_ keywords: [String], in text: String) -> Bool {
        let lower = text.lowercased()
        return keywords.contains { keyword in
            let words = keyword.split { separators.contains($0) }.map(String.init)
            // Cheap test first: this runs on every file name, and almost no keyword matches.
            guard !words.isEmpty, words.allSatisfy({ lower.contains($0) }) else { return false }
            let pattern = words.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: #"[\s_\-.,]*"#)
            var from = text.startIndex
            while from < text.endIndex,
                  let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
                if isKeywordBoundary(match.lowerBound, in: text) {
                    if isKeywordBoundary(match.upperBound, in: text) { return true }
                    if text[match.upperBound].lowercased() == "s",
                       isKeywordBoundary(text.index(after: match.upperBound), in: text) { return true }
                }
                from = text.index(after: match.lowerBound)
            }
            return false
        }
    }

    private static func isKeywordBoundary(_ index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex, index < text.endIndex else { return true }
        if text[text.index(before: index)].isNumber && text[index].isNumber { return false }
        return isWordBoundary(index, in: text)
    }

    private static let separators: Set<Character> = [" ", "_", "-", ".", ","]

    private static func isWordBoundary(_ index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex, index < text.endIndex else { return true }
        let before = text[text.index(before: index)], after = text[index]
        guard before.isLetter && after.isLetter else { return true }
        return before.isLowercase && after.isUppercase
    }
}
