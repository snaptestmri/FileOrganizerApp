import XCTest
import Foundation
@testable import FileOrganizerApp

/// Regression tests for problems seen in a real ~/Downloads after organizer runs:
///  (a) identical copies made on name clashes ("Visa2024_<ts>.pdf" ×4, all the same bytes)
///  (b) empty folders left behind
///  (c) duplicated folder structure: fake "person" folders from commas in titles,
///      and files pulled out of project repos / app bundles
final class OrganizerSafetyTests: XCTestCase {

    var root: URL!
    var manager: FileClassificationManager!
    let fm = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fm.temporaryDirectory
            .appendingPathComponent("OrganizerSafetyTests")
            .appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        manager = FileClassificationManager(llmService: FailingLLMService())
        manager.enableTelemetry = false
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
        try super.tearDownWithError()
    }

    @discardableResult
    private func file(_ relative: String, _ content: String = "x") throws -> URL {
        let url = root.appendingPathComponent(relative)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Relative paths under root, hidden entries (.git, .fileorganizer) excluded.
    private func subpaths() -> [String] {
        ((try? fm.subpathsOfDirectory(atPath: root.path)) ?? [])
            .filter { !$0.split(separator: "/").contains { $0.hasPrefix(".") } }
    }

    private func allFiles() -> [String] {
        subpaths().filter { p in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: root.appendingPathComponent(p).path, isDirectory: &isDir) && !isDir.boolValue
        }.sorted()
    }

    private func emptyDirs() -> [String] {
        subpaths().filter { p in
            var isDir: ObjCBool = false
            let path = root.appendingPathComponent(p).path
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return false }
            return ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { $0 != ".DS_Store" }.isEmpty
        }.sorted()
    }

    private func runAI() async throws -> FileMoveResults {
        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
        let plan = try await m.planMoves(progressCallback: { _, _, _, _ in }, classificationCallback: { _, _, _ in })
        return try m.applyMoves(plan).results
    }

    // MARK: (a) identical copies

    func testIdenticalFileAlreadyAtDestinationIsNotCopiedAgain() async throws {
        try file("Media/Photos/IMG_20240101_120000.jpg", "same bytes")
        try file("inbox/IMG_20240101_120000.jpg", "same bytes")

        let results = try await runAI()

        XCTAssertEqual(results.duplicateFiles, 1)
        XCTAssertEqual(allFiles().filter { $0.hasPrefix("Media/Photos/") }, ["Media/Photos/IMG_20240101_120000.jpg"],
                       "no timestamped copy of identical content")
        XCTAssertTrue(allFiles().contains("inbox/IMG_20240101_120000.jpg"), "the duplicate is left where it was, not deleted")
    }

    func testTwoIdenticalSourcesProduceOneCopy() async throws {
        try file("a/IMG_20240101_120000.jpg", "same bytes")
        try file("b/IMG_20240101_120000.jpg", "same bytes")

        let results = try await runAI()

        XCTAssertEqual(results.movedFiles, 1)
        XCTAssertEqual(results.duplicateFiles, 1)
        XCTAssertEqual(allFiles().filter { $0.hasPrefix("Media/") }.count, 1)
    }

    func testSameNameDifferentContentStillKeepsBoth() async throws {
        try file("a/IMG_20240101_120000.jpg", "one")
        try file("b/IMG_20240101_120000.jpg", "two")

        let results = try await runAI()

        XCTAssertEqual(results.movedFiles, 2)
        XCTAssertEqual(allFiles().filter { $0.hasPrefix("Media/Photos/") }.count, 2)
    }

    func testKeywordOrganizerSkipsIdenticalAndAlreadyFiledFiles() throws {
        try file("Finance/Taxes/w2_2023.pdf", "tax")
        try file("old/w2_2023.pdf", "tax")
        let kw = [KeywordEntry(keyword: "w2", subfolder: "Taxes", category: "Finance")]

        let first = try FileMover(sourceFolder: root).runWithProgress(with: kw) { _, _, _ in }
        let second = try FileMover(sourceFolder: root).runWithProgress(with: kw) { _, _, _ in }

        XCTAssertEqual(first.duplicateFiles, 1)
        XCTAssertEqual(first.movedFiles, 0)
        XCTAssertEqual(second.movedFiles, 0, "a re-run must not move filed files onto themselves")
        XCTAssertEqual(allFiles(), ["Finance/Taxes/w2_2023.pdf", "old/w2_2023.pdf"], "no timestamp-renamed copies")
    }

    // MARK: (b) empty folders

    func testFoldersEmptiedByTheRunAreRemoved() async throws {
        try file("Zoom/2021-01-09 meeting/IMG_20210109_093950.jpg")
        _ = try await runAI()
        XCTAssertEqual(emptyDirs(), [], "source folders emptied by the run should not be left behind")
    }

    func testFolderCreatedForAFailedMoveIsRemoved() async throws {
        let locked = root.appendingPathComponent("locked")
        try file("locked/IMG_20240101_120000.jpg")
        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
        let plan = try await m.planMoves(progressCallback: { _, _, _, _ in }, classificationCallback: { _, _, _ in })
        XCTAssertEqual(plan.count, 1)

        // A read-only source folder makes moveItem fail after the target folder could be created.
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let (results, _) = try m.applyMoves(plan)

        XCTAssertEqual(results.errorFiles, 1)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Media").path),
                       "no folder should be left for a file that never arrived")
    }

    func testUntouchedEmptyFoldersAreLeftAlone() async throws {
        try fm.createDirectory(at: root.appendingPathComponent("MyEmptyFolder"), withIntermediateDirectories: true)
        try file("IMG_20240101_120000.jpg")
        _ = try await runAI()
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("MyEmptyFolder").path),
                      "only folders this run emptied may be removed")
    }

    // MARK: (c) duplicated structure

    func testCommaInDocumentTitleIsNotAPerson() {
        let r = SubjectResolver(profile: UserProfile())
        for name in [
            "Writing Cold Emails to Get Referrals, Interviews, and Jobs.pdf",
            "Ultimate Guide to AI Prototyping Tools (Lovable, Bolt, Replit, v0).pdf",
            "Q3 Report, Final.docx",
        ] {
            let meta = FileMetadataTestFactory.make(fileName: name)
            XCTAssertNotEqual(r.resolve(meta).ownership, .other, "\(name) must not become an Others/<person> folder")
        }
    }

    func testNewLastCommaFirstNameIsSuggestedNotFiled() {
        let r = SubjectResolver(profile: UserProfile())
        let meta = FileMetadataTestFactory.make(fileName: "RICHARDSON, JON-PAUL - court order.pdf")
        let s = r.resolve(meta)
        XCTAssertNotEqual(s.ownership, .other)
        XCTAssertEqual(s.suggestedName, "Jon Paul Richardson")
    }

    func testProjectReposAndAppBundlesAreNotPickedApart() async throws {
        try file("TestVault/.git/HEAD", "ref")
        try file("TestVault/package.json", "{}")
        try file("TestVault/notes/IMG_20240101_120000.jpg")
        try file("Sublime Text.app/Contents/Info.plist", "<plist/>")
        try file("IMG_20240202_120000.jpg")

        _ = try await runAI()

        let files = allFiles()
        XCTAssertTrue(files.contains("TestVault/notes/IMG_20240101_120000.jpg"), "files inside a repo stay in the repo")
        XCTAssertTrue(files.contains("TestVault/package.json"))
        XCTAssertTrue(files.contains("Sublime Text.app/Contents/Info.plist"), "app bundle contents stay put")
        XCTAssertTrue(files.contains("Media/Photos/IMG_20240202_120000.jpg"), "loose files are still organised")
    }

    // MARK: Duplicate finder across folders

    func testDuplicateFinderScansSubfoldersAcrossSeveralRoots() throws {
        let docs = root.appendingPathComponent("Documents")
        let downloads = root.appendingPathComponent("Downloads")
        try file("Documents/Claude/Projects/LAYAR_v3.docx", "spec")
        try file("Downloads/Projects/LAYAR_v3.docx", "spec")
        try file("Downloads/other.txt", "different")
        try file("Downloads/repo/.git/HEAD", "ref")
        try file("Downloads/repo/LICENSE", "spec")   // inside a code project: ignored

        let groups = DuplicateFinder.findDuplicates(in: [docs, downloads])

        XCTAssertEqual(groups.count, 1)
        let group = try XCTUnwrap(groups.first)
        XCTAssertEqual(Set(group.files.map { $0.lastPathComponent }), ["LAYAR_v3.docx"])
        XCTAssertEqual(group.files.count, 2)
    }
}

/// Builds metadata for a file name without touching disk.
enum FileMetadataTestFactory {
    static func make(fileName: String) -> FileMetadata {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName)
        try? "x".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: dir) }
        return FileMetadata.extract(from: url)!
    }
}
