import XCTest
import Foundation
@testable import FileOrganizerApp

/// Low-confidence review, learning from saved labels, unknown LLM folders, and interrupted runs.
final class ReviewAndLearningTests: XCTestCase {

    var root: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fm.temporaryDirectory.appendingPathComponent("ReviewTests").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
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

    private func mover(llm: LLMService = FailingLLMService(), past: PastAnswers = .none) -> AIClassifierMover {
        let builder = ClassificationPromptBuilder()
        builder.pastAnswers = past
        let manager = FileClassificationManager(llmService: llm, promptBuilder: builder)
        manager.enableTelemetry = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
    }

    private func answer(_ category: String, _ subfolder: String, _ confidence: Double) -> StubLLMService {
        let stub = StubLLMService()
        stub.fixedResponse = #"{"category":"\#(category)","subfolder":"\#(subfolder)","confidence":\#(confidence),"reasoning":"stub reason"}"#
        return stub
    }

    private func label(_ item: PlannedMove, _ category: String, _ subfolder: String) -> ClassificationLabel {
        ClassificationLabel(item: item, correctCategory: category, correctSubfolder: subfolder)
    }

    // MARK: - Low-confidence review

    func testLowConfidenceFileIsHeldUntilConfirmed() async throws {
        let source = try file("qzx.pdf")   // no signal: Personal/General at 0.45
        let m = mover()
        var files = try await m.classifyAll()

        let held = m.buildPlan(from: files)
        XCTAssertEqual(held.report.rows[0].action, .needsReview)
        XCTAssertEqual(held.report.rows[0].proposedLocation, "Personal/General", "the guess is still shown")
        XCTAssertNotNil(held.report.rows[0].reason)
        XCTAssertTrue(held.plan.isEmpty)
        _ = try m.applyMoves(held.plan)
        XCTAssertTrue(fm.fileExists(atPath: source.path))

        files[0] = m.confirming(files[0])
        let confirmed = m.buildPlan(from: files)
        XCTAssertEqual(confirmed.report.rows[0].action, .move)
        XCTAssertEqual(confirmed.plan.count, 1)
    }

    func testCorrectingOrPickingTheSameFolderReleasesAHeldFile() async throws {
        try file("qzx.pdf")
        let m = mover()
        let item = try await m.classifyAll()[0]
        for (category, subfolder) in [("Finance", "Taxes"), ("Personal", "General")] {
            let checked = m.correcting(item, category: category, subfolder: subfolder)
            XCTAssertEqual(m.buildPlan(from: [checked]).report.rows[0].action, .move)
        }
    }

    func testThresholdIsInclusive() async throws {
        try file("qzx.pdf")
        let below = try await mover(llm: answer("Finance", "Bills", 0.69)).planWithDryRun().report
        let at = try await mover(llm: answer("Finance", "Bills", 0.70)).planWithDryRun().report
        XCTAssertEqual(below.rows[0].action, .needsReview)
        XCTAssertEqual(at.rows[0].action, .move)
    }

    func testUnsureDefaultFolderAnswerIsHeld() async throws {
        try file("qzx.pdf")
        let unsure = try await mover(llm: answer("Personal", "General", 0.75)).planWithDryRun().report
        let sure = try await mover(llm: answer("Personal", "General", 0.85)).planWithDryRun().report
        XCTAssertEqual(unsure.rows[0].action, .needsReview)
        XCTAssertEqual(sure.rows[0].action, .move)
    }

    func testHeldFileDoesNotReserveAName() async throws {
        try file("a/qzx.pdf", "one")
        try file("b/qzx.pdf", "two")
        let m = mover()
        var files = try await m.classifyAll()
        files[1] = m.confirming(files[1])
        let rows = m.buildPlan(from: files).report.rows
        XCTAssertEqual(rows[0].action, .needsReview)
        XCTAssertEqual(rows[1].action, .move, "not renamed because of a file that is staying put")
    }

    // MARK: - Learning from labels

    func testSameFileGetsTheUsersAnswerWithAnyEngineAndAfterMoving() async throws {
        try file("inbox/IMG_1.jpg")
        let first = try await mover().classifyAll()[0]
        let past = PastAnswers(labels: [label(first, "Career", "Notes")], shareWithLLM: false)

        let m = mover(past: past)
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.rows[0].proposedLocation, "Career/Notes")
        XCTAssertEqual(report.rows[0].action, .move)
        _ = try m.applyMoves(plan)
        let again = try await m.planWithDryRun().report
        XCTAssertEqual(again.rows[0].action, .noChange, "a later run must not move it back")
    }

    func testReusedNameWithDifferentTextIsNotTreatedAsTheSameFile() async throws {
        let url = try file("inbox/scan.txt", "first document")
        let first = try await mover().classifyAll()[0]
        let past = PastAnswers(labels: [label(first, "Legal", "Contracts")], shareWithLLM: false)
        try "something else".write(to: url, atomically: true, encoding: .utf8)
        let second = try await mover(past: past).classifyAll()[0]
        XCTAssertNotEqual(second.classification.method, .user)
    }

    func testSimilarLabelsReachThePromptOnlyWhenSharingIsOn() async throws {
        try file("inbox/Acme retro minutes.txt", "a")
        try file("inbox/Holiday recipe.txt", "b")
        let files = try await mover().classifyAll()
        let labels = files.map { label($0, "Career", "Notes") }
        try file("new/Acme planning minutes.txt", "c")
        let new = try XCTUnwrap(FileMetadata.extract(from: root.appendingPathComponent("new/Acme planning minutes.txt")))

        let builder = ClassificationPromptBuilder()
        builder.pastAnswers = PastAnswers(labels: labels, shareWithLLM: true)
        let shared = builder.buildPrompt(metadata: new, preCategory: nil)
        XCTAssertTrue(shared.contains("Acme retro minutes.txt"))
        XCTAssertFalse(shared.contains("Holiday recipe.txt"), "unrelated labels are left out")

        builder.pastAnswers = PastAnswers(labels: labels, shareWithLLM: false)
        XCTAssertFalse(builder.buildPrompt(metadata: new, preCategory: nil).contains("Acme retro minutes.txt"),
                       "file names from earlier runs must not go to a cloud service")
    }

    func testFixUpRulesDoNotUndoALearnedCorrection() async throws {
        // The rules turn Resumes into Job Prep for names that do not look like a CV.
        try file("Zorblat profile A.txt", "a")
        let old = try await mover().classifyAll()[0]
        try fm.removeItem(at: old.source)
        try file("Zorblat profile B.txt", "b")

        let without = try await mover(llm: answer("Career", "Resumes", 0.9)).classifyAll()[0]
        XCTAssertEqual(without.classification.subfolder, "Job Prep")
        let past = PastAnswers(labels: [label(old, "Career", "Resumes")], shareWithLLM: true)
        let with = try await mover(llm: answer("Career", "Resumes", 0.9), past: past).classifyAll()[0]
        XCTAssertEqual(with.classification.subfolder, "Resumes")
    }

    // MARK: - Unknown LLM folders

    func testUnknownFolderFallsBackToRulesAndSaysSo() async throws {
        try file("qzx.pdf")
        let c = try await mover(llm: answer("Career", "Networking", 0.95)).classifyAll()[0].classification
        XCTAssertEqual(c.method, .fallback)
        XCTAssertNotEqual(c.subfolder, "Resumes", "must not default to the first Career folder")
        XCTAssertTrue(c.needsReview)
        XCTAssertTrue(c.reasoning?.contains("LLM suggested Career/Networking") == true, c.reasoning ?? "nil")
    }

    func testRejectedAnswerDoesNotKeepItsConfidence() async throws {
        try file("qzx.pdf")
        let c = try await mover(llm: answer("Personal", "Identity", 0.97)).classifyAll()[0].classification
        XCTAssertEqual(c.subfolder, "General")
        XCTAssertTrue(c.needsReview)
    }

    func testLLMFailureIsInTheReasonButChoosingRulesIsNot() async throws {
        try file("qzx.pdf")
        let failed = try await mover(llm: FailingLLMService(errorMessage: "API key not configured")).classifyAll()[0]
        XCTAssertTrue(failed.classification.reasoning?.contains("API key not configured") == true)
        let rules = try await mover().classifyAll()[0]
        XCTAssertFalse(rules.classification.reasoning?.contains("LLM") == true)
    }

    // MARK: - Interrupted run

    func testMovesAreLoggedBeforeTheyHappenAndCanBeUndoneAfterACrash() async throws {
        let sources = try (1...3).map { try file("IMG_\($0).jpg", "photo \($0)") }
        let m = mover()
        let plan = try await m.planWithDryRun().plan
        let copy = root.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).jsonl")
        defer { try? fm.removeItem(at: copy) }

        // Capture the disk state just before the third file: two moved, run unfinished.
        var journalName = ""
        let (_, finished) = try m.applyMoves(plan) { current, _, _ in
            guard current == 3, let journal = MoveLog.interrupted(in: self.root) else { return }
            journalName = journal.lastPathComponent
            try? self.fm.copyItem(at: journal, to: copy)
        }
        XCTAssertNil(MoveLog.interrupted(in: root), "a finished run leaves no in-progress log")
        XCTAssertEqual(try MoveLog.load(from: XCTUnwrap(finished)).entries.count, 3)
        try fm.removeItem(at: XCTUnwrap(finished))

        // Put the crash-time log back, with a last line cut off mid-write.
        let handle = try FileHandle(forWritingTo: copy)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"from":"/x"#.utf8))
        try handle.close()
        try fm.copyItem(at: copy, to: MoveLog.directory(in: root).appendingPathComponent(journalName))

        let log = try XCTUnwrap(MoveLog.interrupted(in: root))
        XCTAssertEqual(try MoveLog.load(from: log).entries.count, 2)
        XCTAssertEqual(try AIClassifierMover.undo(logAt: log).restored, 2)
        XCTAssertEqual(sources.filter { fm.fileExists(atPath: $0.path) }.count, 2)
        XCTAssertNil(MoveLog.interrupted(in: root))
    }

    func testPartlyUndoneInterruptedLogCanBeRetried() async throws {
        let source = try file("IMG_1.jpg", "photo")
        let filed = try file("Media/Photos/IMG_1.jpg", "filed")
        let log = MoveLog(createdAt: Date(), sourceFolder: root.path,
                          entries: [.init(from: source.path, to: filed.path)])
        try fm.createDirectory(at: MoveLog.directory(in: root), withIntermediateDirectories: true)
        let url = log.url(in: root, inProgress: true)
        try log.save(to: url)

        XCTAssertEqual(try AIClassifierMover.undo(logAt: url).conflicts, 1)
        try fm.removeItem(at: source)
        XCTAssertEqual(try AIClassifierMover.undo(logAt: url).restored, 1)
    }

    func testWithoutRulesAFailedAnswerWaitsForReviewAndSaysWhy() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NoRules-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // The rules would file this under Finance/Bills with high confidence.
        try "x".write(to: folder.appendingPathComponent("invoice.pdf"), atomically: true, encoding: .utf8)
        let manager = FileClassificationManager(llmService: FailingLLMService(errorMessage: "no connection"))
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false

        let (plan, report) = try await AIClassifierMover(sourceFolder: folder, classificationManager: manager).planWithDryRun()

        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(report.rows[0].action, .needsReview)
        XCTAssertTrue(report.rows[0].reason?.contains("no connection") == true, report.rows[0].reason ?? "nil")
    }
}
