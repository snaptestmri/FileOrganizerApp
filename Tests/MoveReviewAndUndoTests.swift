import XCTest
import Foundation
@testable import FileOrganizerApp

/// Covers the review-before-move flow, the move log, undo, and the duplicate-checker hash.
final class MoveReviewAndUndoTests: XCTestCase {

    var root: URL!
    var manager: FileClassificationManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoveReviewAndUndoTests")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // FailingLLMService forces the deterministic rule-based fallback.
        manager = FileClassificationManager(llmService: FailingLLMService())
        manager.enableTelemetry = false
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        manager = nil
        try super.tearDownWithError()
    }

    private func makeFile(_ name: String, in folder: URL? = nil, content: String = "x") throws -> URL {
        let dir = folder ?? root!
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func mover() -> AIClassifierMover {
        AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
    }

    // MARK: - Plan

    func testPlanMovesDoesNotTouchDisk() async throws {
        let a = try makeFile("2023_W2_tax_form.pdf")
        let b = try makeFile("IMG_20240101_120000.jpg")

        let plan = try await mover().planMoves(progressCallback: { _, _, _, _ in },
                                               classificationCallback: { _, _, _ in })

        XCTAssertEqual(plan.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path), "planning must not move files")
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path), "planning must not move files")
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(Set(entries), [a.lastPathComponent, b.lastPathComponent], "planning must not create folders")
    }

    func testPlanSkipsFilesAlreadyInTheirFolder() async throws {
        _ = try makeFile("IMG_20240101_120000.jpg", in: root.appendingPathComponent("Media/Photos"))
        let plan = try await mover().planMoves(progressCallback: { _, _, _, _ in },
                                               classificationCallback: { _, _, _ in })
        XCTAssertTrue(plan.isEmpty)
    }

    func testProgressTotalMatchesFilesClassified() async throws {
        _ = try makeFile("a.txt")
        _ = try makeFile("b.txt")
        var lastCurrent = 0
        var lastTotal = 0
        _ = try await mover().planMoves(progressCallback: { c, t, _, _ in lastCurrent = c; lastTotal = t },
                                        classificationCallback: { _, _, _ in })
        XCTAssertEqual(lastCurrent, lastTotal, "progress should reach 100%")
    }

    // MARK: - Apply + undo

    func testApplyWritesLogAndUndoRestores() async throws {
        let a = try makeFile("2023_W2_tax_form.pdf", content: "tax")
        let b = try makeFile("IMG_20240101_120000.jpg", content: "photo")
        let m = mover()

        let plan = try await m.planMoves(progressCallback: { _, _, _, _ in },
                                         classificationCallback: { _, _, _ in })
        let (results, logURL) = try m.applyMoves(plan)

        XCTAssertEqual(results.movedFiles, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))
        let log = try XCTUnwrap(logURL)
        XCTAssertTrue(log.path.contains("/.fileorganizer/"), "log lives in hidden folder so rescans skip it")
        XCTAssertEqual(try MoveLog.load(from: log).entries.count, 2)

        let undo = try AIClassifierMover.undo(logAt: log)

        XCTAssertEqual(undo.restored, 2)
        XCTAssertEqual(try String(contentsOf: a), "tax")
        XCTAssertEqual(try String(contentsOf: b), "photo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path), "fully undone log is removed")
        let visible = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { !$0.hasPrefix(".") }
        XCTAssertEqual(Set(visible), [a.lastPathComponent, b.lastPathComponent], "empty folders created by the run are removed")
    }

    func testUndoNeverOverwritesAndKeepsEntryForRetry() async throws {
        let a = try makeFile("2023_W2_tax_form.pdf", content: "original")
        let m = mover()
        let plan = try await m.planMoves(progressCallback: { _, _, _, _ in },
                                         classificationCallback: { _, _, _ in })
        let (_, logURL) = try m.applyMoves(plan)
        let log = try XCTUnwrap(logURL)

        // A new file now occupies the original path.
        try "newer".write(to: a, atomically: true, encoding: .utf8)

        let undo = try AIClassifierMover.undo(logAt: log)
        XCTAssertEqual(undo.restored, 0)
        XCTAssertEqual(undo.conflicts, 1)
        XCTAssertEqual(try String(contentsOf: a), "newer", "undo must not overwrite")
        XCTAssertEqual(try MoveLog.load(from: log).entries.count, 1, "conflicting entry kept for a retry")
    }

    func testApplySkipsFilesRemovedAfterReview() async throws {
        let a = try makeFile("2023_W2_tax_form.pdf")
        let m = mover()
        let plan = try await m.planMoves(progressCallback: { _, _, _, _ in },
                                         classificationCallback: { _, _, _ in })
        try FileManager.default.removeItem(at: a)
        let (results, logURL) = try m.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 0)
        XCTAssertEqual(results.skippedFiles, 1)
        XCTAssertNil(logURL)
    }

    // MARK: - Duplicate checker hash

    func testSha256MatchesStandardVector() {
        XCTAssertEqual(Data("abc".utf8).sha256(),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testSha256DistinguishesDifferentContent() {
        XCTAssertNotEqual(Data("file one".utf8).sha256(), Data("file two".utf8).sha256())
    }
}
