import Foundation

/// Maps text signals to canonical region slugs for path segments (when ≠ user default).
enum RegionCatalog {

    struct RegionRule {
        let slug: String
        /// Whole words or phrases, in any case.
        let keywords: [String]
        /// Short forms that count only in capitals: "NY" in an address, "UK" anywhere.
        /// In lowercase or inside a word ("company", "America") they mean nothing.
        var statePostalCode: String? = nil
        var abbreviations: [String] = []
    }

    static let rules: [RegionRule] = [
        RegionRule(slug: "California", keywords: [
            "california", "pge", "pg&e", "edd.ca.gov", "dmv.ca", "franchise tax board", "sacramento"
        ], statePostalCode: "CA"),
        RegionRule(slug: "New-York", keywords: ["new york", "nyc"], statePostalCode: "NY"),
        RegionRule(slug: "Texas", keywords: ["texas"], statePostalCode: "TX"),
        RegionRule(slug: "India", keywords: [
            "india", "aadhaar", "aadhar", "pan card", "mumbai", "delhi", "bangalore",
            "vfs global", "uidai"
        ]),
        RegionRule(slug: "United-Kingdom", keywords: ["united kingdom", "england", "scotland", "wales"],
                   abbreviations: ["UK", "U.K."]),
    ]

    /// An address is a strong signal, so it outranks a short keyword.
    private static let addressStrength = 8

    /// Returns the best-matching region slug and match strength (longer keywords are stronger).
    static func detectRegion(in text: String) -> (slug: String, strength: Int, keyword: String)? {
        var best: (slug: String, strength: Int, keyword: String)?
        func consider(_ slug: String, _ strength: Int, _ keyword: String) {
            if strength > (best?.strength ?? 0) { best = (slug, strength, keyword) }
        }
        for rule in rules {
            for keyword in rule.keywords where PhraseMatch.contains(keyword, in: text) {
                consider(rule.slug, keyword.count, keyword)
            }
            if let code = rule.statePostalCode, isInAddress(code, text) {
                consider(rule.slug, addressStrength, code)
            }
            for short in rule.abbreviations where hasCapitals(short, text) {
                consider(rule.slug, short.count, short)
            }
        }
        return best
    }

    /// "Albany, NY", "Albany NY 12207" or "(NY)", in capitals.
    private static func isInAddress(_ code: String, _ text: String) -> Bool {
        text.range(of: #"(,\s*\#(code)(?![A-Za-z0-9])|(?<![A-Za-z0-9])\#(code)[\s_-]+\d{5}(?!\d)|\(\#(code)\))"#,
                   options: .regularExpression) != nil
    }

    private static func hasCapitals(_ short: String, _ text: String) -> Bool {
        text.range(of: #"(?<![A-Za-z0-9])\#(NSRegularExpression.escapedPattern(for: short))(?![A-Za-z0-9])"#,
                   options: .regularExpression) != nil
    }

    static func pathRegionSegment(
        detectedSlug: String?,
        defaultSlug: String?
    ) -> String? {
        guard let detected = detectedSlug, !detected.isEmpty else { return nil }
        guard let defaultSlug, !defaultSlug.isEmpty else { return nil }
        if detected.caseInsensitiveCompare(defaultSlug) == .orderedSame { return nil }
        return detected
    }
}
