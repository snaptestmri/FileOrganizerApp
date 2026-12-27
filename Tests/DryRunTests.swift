import XCTest
import Foundation
@testable import FileOrganizerApp

/// Dry run: file name, current location and proposed location for every file, with nothing moved.
final class DryRunTests: XCTestCase {

    var root: URL!
    var manager: FileClassificationManager!
    let fm = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fm.temporaryDirectory.appendingPathComponent("DryRunTests").appendingPathComponent(UUID().uuidString)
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

    private func snapshot() -> [String] {
        ((try? fm.subpathsOfDirectory(atPath: root.path)) ?? []).sorted()
    }

    private func row(_ report: DryRunReport, _ name: String, in current: String) -> DryRunRow? {
        report.rows.first { $0.fileName == name && $0.currentLocation == current }
    }

    // MARK: - AI organizer

    func testAIDryRunListsEveryFileWithCurrentAndProposedLocation() async throws {
        try file("inbox/IMG_20240101_120000.jpg", "new photo")
        try file("Media/Photos/IMG_20230101_120000.jpg", "filed photo")
        try file("Media/Photos/IMG_20220101_120000.jpg", "dup")
        try file("old/IMG_20220101_120000.jpg", "dup")
        let before = snapshot()

        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
        let report = try await mover.planWithDryRun().report

        XCTAssertEqual(snapshot(), before, "a dry run must not change anything on disk")
        XCTAssertEqual(report.rows.filter { $0.kind == .file }.count, 4, "every file gets a row")

        let moving = try XCTUnwrap(row(report, "IMG_20240101_120000.jpg", in: "inbox"))
        XCTAssertEqual(moving.proposedLocation, "Media/Photos")
        XCTAssertEqual(moving.action, .move)

        XCTAssertEqual(row(report, "IMG_20230101_120000.jpg", in: "Media/Photos")?.action, .noChange)
        XCTAssertEqual(row(report, "IMG_20220101_120000.jpg", in: "old")?.action, .alreadyThere)
        XCTAssertEqual(report.moveCount, 1)
    }

    func testTopLevelFileShowsTopLevelAsCurrentLocation() async throws {
        try file("IMG_20240101_120000.jpg")
        let report = try await AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge()).planWithDryRun().report
        let r = try XCTUnwrap(report.rows.first)
        XCTAssertEqual(r.currentLocation, "")
        XCTAssertTrue(report.csv().contains("IMG_20240101_120000.jpg,(top level),Media/Photos,"))
    }

    func testDryRunPredictsSameRunOutcomes() async throws {
        try file("a/IMG_20240101_120000.jpg", "same")
        try file("b/IMG_20240101_120000.jpg", "same")       // identical → skip
        try file("c/IMG_20240101_120000.jpg", "different")  // same name, new content → renamed

        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
        let (plan, report) = try await mover.planWithDryRun()

        XCTAssertEqual(report.rows.filter { $0.kind == .file }.map(\.action).sorted { $0.rawValue < $1.rawValue },
                       [.move, .moveRenamed, .alreadyThere].sorted { $0.rawValue < $1.rawValue })

        // A real run should put every moved file exactly where the dry run said.
        let (results, _) = try mover.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 2)
        XCTAssertEqual(results.duplicateFiles, 1)
        for r in report.rows where r.action == .move {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(r.proposedLocation)
                .appendingPathComponent(r.proposedName).path), "\(r.proposedName) not where the dry run said")
        }
        let renamed = try XCTUnwrap(report.rows.first { $0.action == .moveRenamed })
        XCTAssertNotEqual(renamed.proposedName, renamed.fileName)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Media/Photos").path).count, 2)
    }

    // MARK: - Keyword organizer

    func testKeywordDryRunIncludesUnmatchedFilesAndMovesNothing() throws {
        try file("w2_2023.pdf", "tax")
        try file("holiday notes.txt")
        let before = snapshot()
        let rules = [KeywordEntry(keyword: "w2", subfolder: "Taxes", category: "Finance")]

        let report = FileMover(sourceFolder: root).dryRun(with: rules)

        XCTAssertEqual(snapshot(), before)
        XCTAssertEqual(row(report, "w2_2023.pdf", in: "")?.proposedLocation, "Finance/Taxes")
        XCTAssertEqual(row(report, "w2_2023.pdf", in: "")?.action, .move)
        XCTAssertEqual(row(report, "holiday notes.txt", in: "")?.action, .noRule)
        XCTAssertEqual(row(report, "holiday notes.txt", in: "")?.proposedLocation, "")
    }

    // MARK: - CSV

    func testCSVHasHeaderAndEscapesCommasAndQuotes() throws {
        try file("Smith, John \"draft\".pdf")
        let report = FileMover(sourceFolder: root).dryRun(with: [])
        let lines = report.csv().split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.first, DryRunReport.csvHeader)
        XCTAssertTrue(lines[1].hasPrefix("\"Smith, John \"\"draft\"\".pdf\",(top level),(top level),"), lines[1])
    }
}
