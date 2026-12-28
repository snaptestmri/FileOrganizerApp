import Foundation

/// Determines document ownership (primary user vs other person) from filename and preview.
final class SubjectResolver {

    private let profile: UserProfile
    private let knownPeople: [KnownPerson]

    init(profile: UserProfile, knownPeople: [KnownPerson] = []) {
        var p = profile
        p.syncDerivedFields()
        self.profile = p
        self.knownPeople = knownPeople
    }

    /// `.other` only for people in Known People. A new name found by its pattern is returned
    /// as `suggestedName` for the user to confirm, because the patterns also match non-names.
    func resolve(_ metadata: FileMetadata) -> SubjectResolution {
        let fileName = metadata.fileName
        let preview = metadata.contentPreview ?? ""

        // A full name beats a partial match: "RICHARDSON, MARY" is not the known Jon Richardson.
        let namePatternScore = 4.0
        var known = bestKnownPerson(fileName: fileName, preview: preview)
        let new = newName(in: fileName)
        if new != nil, let score = known?.score, score < namePatternScore { known = nil }
        let otherName = known?.person.displayName ?? new
        let (mineScore, mineSignals) = primaryScore(fileName: fileName, preview: preview, ignoring: otherName)
        let threshold = 1.5

        if let known, known.score > mineScore + threshold {
            return SubjectResolution(
                ownership: .other,
                primarySubjectName: known.person.displayName,
                subjectSlug: UserProfile.personSlug(from: known.person.displayName),
                confidence: min(0.98, 0.75 + known.score * 0.05),
                method: .rules,
                signals: mineSignals + known.signals
            )
        }

        var suggestion: String?
        if known == nil, profile.enableSubjectFolders, namePatternScore > mineScore + threshold {
            suggestion = otherName
        }

        if mineScore > 0 {
            return SubjectResolution(
                ownership: .mine,
                primarySubjectName: profile.fullName.nilIfEmpty,
                subjectSlug: nil,
                confidence: min(0.98, 0.8 + mineScore * 0.03),
                method: .rules,
                signals: mineSignals,
                suggestedName: suggestion
            )
        }

        return SubjectResolution(
            ownership: .unknown,
            primarySubjectName: nil,
            subjectSlug: nil,
            confidence: 0.45,
            method: .rules,
            signals: [suggestion.map { "possible-person:\($0)" } ?? "no-subject-signal"],
            suggestedName: suggestion
        )
    }

    // MARK: - Private

    /// How strongly the file points to the user. Words that are also in `otherName` do not
    /// count: a shared surname is not a sign that the file is the user's.
    private func primaryScore(fileName: String, preview: String, ignoring otherName: String?) -> (Double, [String]) {
        var score = 0.0
        var signals: [String] = []
        for token in profile.profileMatchTokens() where token.count >= 3 {
            if let otherName, PhraseMatch.contains(token, in: otherName) { continue }
            if PhraseMatch.contains(token, in: fileName) {
                score += token.count >= 8 ? 3.0 : 2.0
                signals.append("profile:\(token)")
            } else if PhraseMatch.contains(token, in: preview) {
                score += 1.5
                signals.append("preview-profile:\(token)")
            }
        }
        return (score, signals)
    }

    private func bestKnownPerson(fileName: String, preview: String) -> (person: KnownPerson, score: Double, signals: [String])? {
        let embedded = extractEmbeddedPersonToken(from: fileName.lowercased())
        var best: (person: KnownPerson, score: Double, signals: [String])?
        for person in knownPeople {
            var score = 0.0
            var signals: [String] = []
            for token in person.matchTokens where token.count >= 3 {
                if PhraseMatch.contains(token, in: fileName) {
                    score += 2.5
                    signals.append("known:\(token)")
                } else if PhraseMatch.contains(token, in: preview) {
                    score += 1.5
                    signals.append("preview-known:\(token)")
                }
            }
            if Self.nameOrders(person.displayName).contains(where: { PhraseMatch.contains($0, in: fileName) }) {
                score = max(score, 4.0)
                signals.append("known-name")
            }
            if let embedded, matches(person, token: embedded) {
                score = max(score, 3.0)
                signals.append("pattern:embedded-\(embedded)")
            }
            if score > (best?.score ?? 0) { best = (person, score, signals) }
        }
        return best
    }

    /// "Jamie Morgan" and "Morgan Jamie"; single words are left to the match tokens.
    private static func nameOrders(_ displayName: String) -> [String] {
        let words = displayName.split(separator: " ").map(String.init)
        guard words.count >= 2, let last = words.last else { return [] }
        return [displayName, ([last] + words.dropLast()).joined(separator: " ")]
    }

    private func matches(_ person: KnownPerson, token: String) -> Bool {
        person.matchTokens.contains { token.contains($0) || $0.contains(token) }
            || person.displayName.lowercased().contains(token)
    }

    /// A name from the "LAST, FIRST" or "First_Last_Estate" pattern that is not the user's
    /// and has not been ruled out before.
    private func newName(in fileName: String) -> String? {
        guard let name = extractLastCommaFirstName(from: fileName) ?? extractEstateName(from: fileName.lowercased()),
              !isPrimaryUser(name) else { return nil }
        let ruledOut = (profile.notOtherPeople ?? []).contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        return ruledOut ? nil : name
    }

    /// First name and surname must both match, so a relative or a namesake is not taken for the user.
    private func isPrimaryUser(_ name: String) -> Bool {
        let full = profile.fullName.split(separator: " ").map(String.init)
        if full.count >= 2, let first = full.first, let last = full.last {
            return PhraseMatch.contains(last, in: name)
                && ([first] + profile.nameAliases).contains {
                    $0.caseInsensitiveCompare(last) != .orderedSame && PhraseMatch.contains($0, in: name)
                }
        }
        return (full + profile.nameAliases).contains { PhraseMatch.contains($0, in: name) }
    }

    /// "LAST, FIRST - anything.pdf" → "First Last".
    ///
    /// Only when both sides look like a personal name. Titles that merely contain a comma
    /// ("Writing Cold Emails to Get Referrals, Interviews, and Jobs") used to be read as a
    /// person and filed under Others/<title>/Career/…, repeating the category tree.
    private func extractLastCommaFirstName(from fileName: String) -> String? {
        var base = (fileName as NSString).deletingPathExtension
        if let dash = base.range(of: " -") { base = String(base[..<dash.lowerBound]) }
        let parts = base.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let last = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let first = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard last.count >= 2, first.count >= 2,
              Self.looksLikeNamePart(last), Self.looksLikeNamePart(first) else { return nil }
        let lastWords = last.split(separator: " ").map { $0.capitalized }.joined(separator: " ")
        let firstWords = first.replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
        return "\(firstWords) \(lastWords)"
    }

    /// 1–3 words of letters (plus - ' .), none of them a common title or document word.
    private static func looksLikeNamePart(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0 == " " })
        guard (1...3).contains(words.count) else { return false }
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: "-'."))
        for word in words {
            guard word.unicodeScalars.allSatisfy(allowed.contains) else { return false }
            if notNameWords.contains(word.lowercased()) { return false }
        }
        return true
    }

    private static let notNameWords: Set<String> = [
        "a", "an", "and", "or", "the", "to", "of", "for", "in", "on", "with", "by", "at", "from", "vs",
        "final", "draft", "copy", "report", "summary", "notes", "guide", "template", "version",
        "interview", "interviews", "job", "jobs", "resume", "letter", "invoice", "receipt", "statement",
        "tools", "plan", "review", "update", "part", "chapter", "volume", "edition", "inc", "llc", "ltd",
        "my", "our", "real", "tax", "taxes", "federal", "state", "city", "county", "bank", "insurance",
        "medical", "legal", "health", "school", "home", "house", "car", "travel", "photos", "bill", "bills"
    ]

    private func extractEstateName(from lowerName: String) -> String? {
        guard lowerName.contains("estate") else { return nil }
        let parts = lowerName.split(separator: "_")
        guard parts.count >= 2 else { return nil }
        let nameParts = parts.prefix(while: { !$0.contains("estate") })
        guard nameParts.count >= 2 else { return nil }
        let stripped = nameParts.map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        }
        guard Self.looksLikeNamePart(stripped.joined(separator: " ")) else { return nil }
        return stripped.map { $0.capitalized }.joined(separator: " ")
    }

    private func extractEmbeddedPersonToken(from lowerName: String) -> String? {
        if let range = lowerName.range(of: "grievance_") {
            let tail = lowerName[range.upperBound...]
            let token = tail.split(separator: "_").first.map(String.init) ?? ""
            return token.count >= 3 ? token : nil
        }
        if let range = lowerName.range(of: "grievance ") {
            let tail = lowerName[range.upperBound...]
            let token = tail.split(separator: " ").first.map(String.init) ?? ""
            return token.count >= 3 ? token : nil
        }
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
