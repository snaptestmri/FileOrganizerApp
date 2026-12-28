import XCTest
@testable import FileOrganizerApp

/// Decisions about made-up folder trees. Nothing here touches the disk.
final class FolderPlannerTests: XCTestCase {

    /// Answers by folder name; everything else has one theme.
    private struct StubJudge: ThemeJudge {
        var answers: [String: ThemeResult.Verdict] = [:]
        func judge(_ question: ThemeQuestion) async -> ThemeResult {
            ThemeResult(verdict: answers[question.folderName] ?? .oneTheme, themes: [question.folderName], reason: "stub")
        }
    }

    private func folder(_ path: String, _ kind: FolderNode.Kind = .ordinary, files: [String] = [], _ folders: [FolderNode] = []) -> FolderNode {
        let url = path.isEmpty ? URL(fileURLWithPath: "/root") : URL(fileURLWithPath: "/root/" + path)
        return FolderNode(url: url, path: path, kind: kind, files: files.map(url.appendingPathComponent), folders: folders)
    }

    private func plan(_ folders: [FolderNode], _ answers: [String: ThemeResult.Verdict] = [:],
                      choices: [String: FolderDecision] = [:]) async -> FolderPlan {
        await FolderPlanner(judge: StubJudge(answers: answers), decisions: choices)
            .plan(folder("", .container, folders))
    }

    private func choice(_ path: String, _ choice: FolderChoice?, separate: Bool = false) -> [String: FolderDecision] {
        [path: FolderDecision(root: "/root", path: path, choice: choice, separate: separate)]
    }

    private func names(_ plan: FolderPlan) -> [[String]] { plan.bundles.map { $0.members.map(\.path) } }

    func testOneThemeAtTheTopStopsTheSearch() async {
        let p = await plan([folder("Trip", files: ["a.pdf"], [folder("Trip/Photos", files: ["b.jpg"])])])
        XCTAssertEqual(names(p), [["Trip"]])
        XCTAssertTrue(p.looseFiles.isEmpty)
    }

    func testSplitParentStillMovesItsOneThemeChildWhole() async {
        let p = await plan([folder("Stuff", files: ["cv.docx"], [folder("Stuff/Smith v Jones", files: ["b.pdf"])])],
                           ["Stuff": .differentThemes])
        XCTAssertEqual(names(p), [["Stuff/Smith v Jones"]])
        XCTAssertEqual(p.looseFiles.map(\.lastPathComponent), ["cv.docx"])
        XCTAssertEqual(p.opened.map(\.node.path), ["Stuff"])
    }

    func testSplitChildTravelsWithAOneThemeParent() async {
        let p = await plan([folder("Trip", files: ["a.pdf"], [folder("Trip/Misc", files: ["b", "c"])])],
                           ["Misc": .differentThemes])
        XCTAssertEqual(names(p), [["Trip"]])
        XCTAssertNil(p.bundles[0].hold)
    }

    func testUnsureFolderIsKeptWholeAndHeld() async {
        let p = await plan([folder("Mix", files: ["a", "b"])], ["Mix": .unsure])
        XCTAssertEqual(names(p), [["Mix"]])
        XCTAssertNotNil(p.bundles[0].hold)
    }

    func testProtectedFolderAtAnyDepthHoldsTheParent() async {
        let deep = folder("Work", files: ["a"], [folder("Work/Src", files: ["b"], [folder("Work/Src/app", .protected)])])
        let p = await plan([deep])
        XCTAssertEqual(names(p), [["Work"]])
        XCTAssertTrue(p.bundles[0].hold?.contains("app") ?? false)

        let kept = await plan([deep], choices: choice("Work", .keepTogether))
        XCTAssertNil(kept.bundles[0].hold)
    }

    func testFiledProtectedAndEmptyFoldersAreIgnored() async {
        let p = await plan([folder("repo", .protected), folder("Empty"),
                            folder("Finance", .container, [folder("Finance/Taxes", .container, [folder("Finance/Taxes/2023", .filed)])])])
        XCTAssertTrue(p.bundles.isEmpty && p.opened.isEmpty && p.looseFiles.isEmpty)
    }

    // MARK: - Numbered sets

    func testNumberedSiblingsAndYearsMoveAsOne() async {
        let p = await plan([folder("Taxes 2023", files: ["a"]), folder("Photos", files: ["x"]), folder("Taxes 2024", files: ["b"])])
        XCTAssertEqual(names(p), [["Taxes 2023", "Taxes 2024"], ["Photos"]])
        XCTAssertNil(p.bundles[0].wrapper)
    }

    func testMemberWithDifferentThemesLeavesTheSet() async {
        let p = await plan([folder("Week 1", files: ["a"]), folder("Week 2", files: ["b"]), folder("Week 3", files: ["c", "d"])],
                           ["Week 3": .differentThemes])
        XCTAssertEqual(names(p), [["Week 1", "Week 2"]])
        XCTAssertEqual(p.opened.map(\.node.path), ["Week 3"])
    }

    func testBareNamesKeepTheirParentsNameUnlessItIsAContainer() async {
        let discs = [folder("Abbey Road/Disc 1", files: ["a"]), folder("Abbey Road/Disc 2", files: ["b"])]
        let inside = await plan([folder("Abbey Road", files: ["bill.pdf"], discs)], ["Abbey Road": .differentThemes])
        XCTAssertEqual(inside.bundles[0].wrapper, "Abbey Road")

        let top = await plan([folder("2023", files: ["a"]), folder("2024", files: ["b"])])
        XCTAssertEqual(names(top), [["2023", "2024"]])
        XCTAssertNil(top.bundles[0].wrapper)
    }

    // MARK: - Choices

    func testChoices() async {
        let trip = folder("Trip", files: ["a.pdf"], [folder("Trip/Photos", files: ["b.jpg"])])

        let sorted = await plan([trip], choices: choice("Trip", .sortIndividually))
        XCTAssertEqual(names(sorted), [["Trip/Photos"]])
        XCTAssertEqual(sorted.looseFiles.map(\.lastPathComponent), ["a.pdf"])

        let left = await plan([trip], choices: choice("Trip", .leaveInPlace))
        XCTAssertTrue(left.bundles.isEmpty && left.looseFiles.isEmpty)
        XCTAssertEqual(left.leftInPlace.map(\.node.path), ["Trip"])

        let kept = await plan([trip], ["Trip": .differentThemes], choices: choice("Trip", .keepTogether))
        XCTAssertEqual(names(kept), [["Trip"]])
        XCTAssertNil(kept.bundles[0].hold)

        let childLeft = await plan([trip], choices: choice("Trip/Photos", .leaveInPlace))
        XCTAssertNotNil(childLeft.bundles[0].hold)
    }

    func testSeparatingASetOpensNoMember() async {
        var choices = choice("Projects 2023", nil, separate: true)
        choices.merge(choice("Projects 2024", nil, separate: true)) { $1 }
        let p = await plan([folder("Projects 2023", files: ["a"]), folder("Projects 2024", files: ["b"])], choices: choices)
        XCTAssertEqual(names(p), [["Projects 2023"], ["Projects 2024"]])
        XCTAssertTrue(p.opened.isEmpty)
    }
}
