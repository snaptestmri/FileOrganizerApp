import Foundation

/// A folder or file name split into its stem and trailing number: "Course Week 2" → "course", 2.
/// Names with the same `stem` belong to one numbered set.
struct NumberedName: Equatable {
    /// Lowercase name without the number and without a marker such as "part" or "disc".
    let stem: String
    let number: Int
    /// True for "2023" or "Disc 1": without its parent's name, the folder means nothing.
    var isBare: Bool { stem.isEmpty }

    private static let markers: Set<String> = [
        "part", "disc", "disk", "cd", "vol", "volume", "chapter", "week", "module"
    ]
    private static let separators = CharacterSet(charactersIn: " _-.,#()[]")

    /// Nil when `name` does not end in a number.
    init?(_ name: String) {
        let trimmed = name.lowercased().trimmingCharacters(in: Self.separators)
        let digits = String(trimmed.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard let number = Int(digits) else { return nil }
        var rest = String(trimmed.dropLast(digits.count)).trimmingCharacters(in: Self.separators)
        let lastWord = rest.components(separatedBy: Self.separators).last ?? ""
        if Self.markers.contains(lastWord) {
            rest = String(rest.dropLast(lastWord.count)).trimmingCharacters(in: Self.separators)
        }
        self.stem = rest
        self.number = number
    }
}
