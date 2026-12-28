import XCTest
@testable import FileOrganizerApp

final class ThemeRulesTests: XCTestCase {

    private func verdict(_ folder: String, _ names: [String], folders: [String] = []) async -> ThemeResult.Verdict {
        let items = names.map { ThemeItem(name: $0, intent: FileMetadata.detectIntent(in: $0, treatAsFilename: true)) }
            + folders.map { ThemeItem(name: $0, isFolder: true) }
        return await RuleThemeJudge().judge(ThemeQuestion(folderName: folder, items: items)).verdict
    }

    func testClearlyOneTheme() async {
        let single = await verdict("Smith v Jones", ["complaint.pdf"])
        let run = await verdict("Misc", ["scan_001.pdf", "scan_002.pdf", "scan_003.jpg"])
        let page = await verdict("Saved", ["Article.html"], folders: ["Article_files"])
        let word = await verdict("Japan Trip", ["japan hotel.pdf", "japan budget.xlsx", "Japan map.png"])
        let intent = await verdict("Stuff", ["invoice march.pdf", "acme invoice.pdf"])
        XCTAssertEqual([single, run, page, word, intent], Array(repeating: .oneTheme, count: 5))
    }

    func testGenericNameWithTwoClearThemesIsSplit() async {
        let mixed = await verdict("New Folder 2", ["invoice a.pdf", "invoice b.pdf", "visa form.pdf", "passport visa.pdf"])
        XCTAssertEqual(mixed, .differentThemes)
    }

    func testSpecificNameIsNeverSplitByRules() async {
        let named = await verdict("Japan Trip", ["invoice a.pdf", "invoice b.pdf", "visa form.pdf", "passport visa.pdf"])
        XCTAssertEqual(named, .unsure)
    }

    func testFileTypesAloneNeverSplit() async {
        let types = await verdict("Misc", ["alpha.pdf", "beta.jpg", "gamma.xlsx", "delta.mp3"])
        XCTAssertEqual(types, .unsure)
    }
}
