import Foundation

/// One thing directly inside a folder, as the theme test sees it.
struct ThemeItem: Equatable {
    let name: String
    var isFolder = false
    var intent: String? = nil
}

struct ThemeQuestion {
    let folderName: String
    /// Names of the folders above it, outermost first, within the organized folder.
    var parentNames: [String] = []
    let items: [ThemeItem]
}

struct ThemeResult: Equatable {
    enum Verdict: String, Codable { case oneTheme, differentThemes, unsure }
    let verdict: Verdict
    var themes: [String] = []
    let reason: String
}

/// Decides whether a folder's contents serve one purpose.
protocol ThemeJudge {
    func judge(_ question: ThemeQuestion) async -> ThemeResult
}

/// Settles only clear cases, from names alone. File types are never a reason to split.
struct RuleThemeJudge: ThemeJudge {

    func judge(_ question: ThemeQuestion) async -> ThemeResult {
        let same = sharedTheme(question)
        let different = differentThemes(question)
        switch (same, different) {
        case (let theme?, nil):
            return ThemeResult(verdict: .oneTheme, themes: [theme], reason: "contents share a theme: \(theme)")
        case (nil, let themes?):
            return ThemeResult(verdict: .differentThemes, themes: themes,
                               reason: "different themes: \(themes.joined(separator: ", "))")
        default:
            return ThemeResult(verdict: .unsure, reason: "not sure the contents belong together")
        }
    }

    private func sharedTheme(_ q: ThemeQuestion) -> String? {
        guard !q.items.isEmpty else { return nil }
        if q.items.count == 1 { return q.folderName }
        if isNumberedRun(q.items) || isSavedWebPage(q.items) { return q.folderName }
        if !Self.isGeneric(q.folderName) {
            let needed = Double(q.items.count) * 0.8
            for word in PastAnswers.words(in: q.folderName).sorted() {
                let hits = q.items.filter { PastAnswers.words(in: $0.name).contains(word) }.count
                if Double(hits) >= needed { return word }
            }
        }
        if let intent = q.items[0].intent, q.items.allSatisfy({ $0.intent == intent }) {
            return Self.readable(intent)
        }
        return nil
    }

    private func differentThemes(_ q: ThemeQuestion) -> [String]? {
        guard Self.isGeneric(q.folderName) else { return nil }
        let counts = Dictionary(grouping: q.items.compactMap(\.intent), by: { $0 }).filter { $0.value.count >= 2 }
        return counts.count >= 2 ? counts.keys.sorted().map(Self.readable) : nil
    }

    private func isNumberedRun(_ items: [ThemeItem]) -> Bool {
        let names = items.map { NumberedName($0.isFolder ? $0.name : ($0.name as NSString).deletingPathExtension) }
        guard let first = names.first, let stem = first?.stem else { return false }
        return names.allSatisfy { $0?.stem == stem }
    }

    /// "Article.html" next to "Article_files".
    private func isSavedWebPage(_ items: [ThemeItem]) -> Bool {
        guard items.count == 2, let page = items.first(where: { !$0.isFolder }),
              let assets = items.first(where: \.isFolder) else { return false }
        let name = page.name as NSString
        return ["html", "htm"].contains(name.pathExtension.lowercased())
            && assets.name == name.deletingPathExtension + "_files"
    }

    static func readable(_ intent: String) -> String { intent.replacingOccurrences(of: "_", with: " ") }

    /// True for names like "Misc" or "New Folder 2" that say nothing about the contents.
    static func isGeneric(_ name: String) -> Bool {
        let base = name.lowercased()
            .trimmingCharacters(in: CharacterSet.decimalDigits.union(CharacterSet(charactersIn: " _-()")))
        return genericNames.contains(base)
    }

    private static let genericNames: Set<String> = [
        "", "misc", "miscellaneous", "stuff", "new folder", "untitled folder", "untitled", "folder",
        "files", "documents", "downloads", "desktop", "old desktop", "old", "backup", "backups",
        "temp", "tmp", "random", "other", "unsorted", "to sort", "archive"
    ]
}
