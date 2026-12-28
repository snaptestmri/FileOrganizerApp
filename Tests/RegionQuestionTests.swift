import XCTest
@testable import FileOrganizerApp

/// A region found only in a file's text is a question for the user, not a decision.
final class RegionQuestionTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default
    private let statement = "Account statement for Alex, San Jose. Send payments to: PO Box 1, Buffalo, NY 14240"

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("RegionQuestion-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private func put(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    private func mover() -> AIClassifierMover {
        let stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category":"Finance","subfolder":"Bank Statements","confidence":0.95,"reasoning":"x"}"#
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager, profile: UserProfile(homeRegion: "California"))
    }

    func testRegionInTheTextIsAskedAbout() async throws {
        try put("statement.txt", statement)
        let mover = mover()
        let items = try await mover.classifyAll()
        let (plan, report) = mover.buildPlan(from: items)
        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(report.rows[0].action, .needsRegion)
        XCTAssertEqual(report.rows[0].suggestedRegion, "New-York")

        let no = mover.buildPlan(from: [mover.answeringRegion(items[0], isRight: false)])
        XCTAssertEqual(no.report.rows[0].action, .move)
        XCTAssertEqual(no.report.rows[0].proposedLocation, "Finance/Bank Statements")

        let yes = mover.buildPlan(from: [mover.answeringRegion(items[0], isRight: true)])
        XCTAssertEqual(yes.report.rows[0].action, .move)
        XCTAssertEqual(yes.report.rows[0].proposedLocation, "New-York/Finance/Bank Statements")

        XCTAssertEqual(mover.buildPlan(from: [mover.confirming(items[0])]).report.rows[0].proposedLocation, "New-York/Finance/Bank Statements")
    }

    func testAnswerSurvivesACorrectionAndNewPeople() async throws {
        try put("statement.txt", statement)
        let mover = mover()
        let items = try await mover.classifyAll()
        let corrected = mover.correcting(mover.answeringRegion(items[0], isRight: false), category: "Finance", subfolder: "Bills")
        XCTAssertEqual(corrected.relativePath, "Finance/Bills")
        XCTAssertEqual(mover.answeringRegion(corrected, isRight: true).predicted?.subfolder, "Bank Statements", "the correction is kept")
        let updated = mover.updatingPeople(in: [corrected], profile: UserProfile(homeRegion: "California"), knownPeople: [])
        XCTAssertEqual(updated[0].relativePath, "Finance/Bills")
        XCTAssertNil(updated[0].suggestedRegion)
    }

    func testRegionInTheNameNeedsNoQuestion() async throws {
        try put("New York lease.txt", "The State of New York")
        let report = try await mover().planWithDryRun().report
        XCTAssertEqual(report.rows[0].action, .move)
        XCTAssertEqual(report.rows[0].proposedLocation, "New-York/Finance/Bank Statements")
    }

    func testFiledFilesAreNotAskedAboutAgain() async throws {
        try put("Finance/Bank Statements/a.txt", statement)
        try put("New-York/Finance/Bank Statements/b.txt", statement)
        let report = try await mover().planWithDryRun().report
        XCTAssertEqual(report.rows.map(\.action), [.noChange, .noChange])
    }
}
