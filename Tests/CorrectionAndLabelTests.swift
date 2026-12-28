import XCTest
import Foundation
@testable import FileOrganizerApp

/// Correcting a dry-run row changes where that file goes, and every correction or
/// confirmation is saved as a label for measuring and improving the classifier.
final class CorrectionAndLabelTests: XCTestCase {

    var root: URL!
    var labelsFile: URL!
    var mover: AIClassifierMover!
    let fm = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fm.temporaryDirectory.appendingPathComponent("CorrectionTests").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        labelsFile = root.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).jsonl")
        let manager = FileClassificationManager(llmService: FailingLLMService())
        manager.enableTelemetry = false
        mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
        try? fm.removeItem(at: labelsFile)
        try super.tearDownWithError()
    }

    @discardableResult
    private func file(_ relative: String, _ content: String = "x") throws -> URL {
        let url = root.appendingPathComponent(relative)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Corrections change the plan

    func testCorrectionRedirectsTheMoveAndMarksTheRow() async throws {
        try file("inbox/IMG_20240101_120000.jpg")             // fallback: Media/Photos
        var files = try await mover.classifyAll()
        XCTAssertEqual(files[0].relativePath, "Media/Photos")

        files[0] = mover.correcting(files[0], category: "Career", subfolder: "Notes")
        let (plan, report) = mover.buildPlan(from: files)

        XCTAssertEqual(report.rows[0].proposedLocation, "Career/Notes")
        XCTAssertTrue(report.rows[0].corrected)
        XCTAssertEqual(report.rows[0].method, "user")
        XCTAssertEqual(files[0].predicted?.subfolder, "Photos", "the classifier's answer is kept")

        let (results, _) = try mover.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 1)
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("Career/Notes/IMG_20240101_120000.jpg").path))
    }

    func testCorrectingAFileThatWasInPlaceMakesItMove() async throws {
        try file("Media/Photos/IMG_20240101_120000.jpg")
        var files = try await mover.classifyAll()
        XCTAssertEqual(mover.buildPlan(from: files).report.rows[0].action, .noChange)

        files[0] = mover.correcting(files[0], category: "Personal", subfolder: "General")
        let (plan, report) = mover.buildPlan(from: files)
        XCTAssertEqual(report.rows[0].action, .move)
        XCTAssertEqual(plan.count, 1)
    }

    func testPickingTheOriginalAnswerUndoesTheCorrection() async throws {
        try file("inbox/IMG_20240101_120000.jpg")
        var files = try await mover.classifyAll()
        files[0] = mover.correcting(files[0], category: "Career", subfolder: "Notes")
        files[0] = mover.correcting(files[0], category: "Media", subfolder: "Photos")

        XCTAssertNil(files[0].predicted)
        XCTAssertEqual(files[0].classification.method, .fallback)
        XCTAssertFalse(mover.buildPlan(from: files).report.rows[0].corrected)
    }

    // MARK: - Labels

    func testLabelsAreSavedReloadedAndTheLatestPerFileWins() async throws {
        try file("inbox/IMG_20240101_120000.jpg")
        try file("inbox/2023_W2_tax_form.txt", "W-2 Wage and Tax Statement 2023")
        let files = try await mover.classifyAll()
        let store = LabelStore(fileURL: labelsFile)
        let photo = try XCTUnwrap(files.first { $0.fileName.hasPrefix("IMG") })
        let tax = try XCTUnwrap(files.first { $0.fileName.hasPrefix("2023") })

        try store.record(ClassificationLabel(item: photo, correctCategory: "Career", correctSubfolder: "Notes"))
        try store.record(ClassificationLabel(item: photo, correctCategory: "Media", correctSubfolder: "Photos"))   // changed mind
        try store.record(ClassificationLabel(item: tax, correctCategory: tax.classification.category,
                                             correctSubfolder: tax.classification.subfolder))

        let labels = store.labels()
        XCTAssertEqual(labels.count, 2, "one current label per file")
        let photoLabel = try XCTUnwrap(labels.first { $0.fileName.hasPrefix("IMG") })
        XCTAssertEqual(photoLabel.kind, .confirmation, "the later answer replaced the earlier correction")
        XCTAssertEqual(photoLabel.parentFolder, "inbox")
        let taxLabel = try XCTUnwrap(labels.first { $0.fileName.hasPrefix("2023") })
        XCTAssertTrue(taxLabel.isAbout(text: "W-2 Wage and Tax Statement 2023"), "the text the classifier saw is recognised")

        let acc = store.accuracy()
        XCTAssertEqual(acc.total, 2)
        XCTAssertEqual(acc.correct, 2)
    }

    func testCorrectionLabelRecordsBothAnswers() async throws {
        try file("inbox/IMG_20240101_120000.jpg")
        var files = try await mover.classifyAll()
        files[0] = mover.correcting(files[0], category: "Career", subfolder: "Notes")
        let label = ClassificationLabel(item: files[0], correctCategory: "Career", correctSubfolder: "Notes")

        XCTAssertEqual(label.kind, .correction)
        XCTAssertEqual(label.predictedCategory, "Media")
        XCTAssertEqual(label.predictedSubfolder, "Photos")
        XCTAssertEqual(label.correctCategory, "Career")
        XCTAssertFalse(label.wasRight)
    }

    func testUnreadableLinesAreSkipped() throws {
        try "not json\n".write(to: labelsFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(LabelStore(fileURL: labelsFile).labels(), [])
    }
}
