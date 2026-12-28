import XCTest
@testable import FileOrganizerApp

/// Files already in Category/Subfolder stay there and cost no request, unless the user asks for a recheck.
final class FiledFilesTests: XCTestCase {

    private var root: URL!
    private let fm = FileManager.default
    private let filed = ["Finance/Taxes/a.txt", "New-York/Finance/Bills/b.txt", "Others/Jamie Morgan/Legal/Contracts/c.txt",
                         "Others/Jamie Morgan/India/Personal/Health/d.txt"]

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("FiledFilesTests/\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func file(_ path: String, _ text: String = "x") throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Always answers Finance/Receipts, and counts how often it is asked.
    private final class CountingLLM: LLMService {
        private let lock = NSLock()
        private var asked = 0
        var count: Int { lock.withLock { asked } }
        func generateCompletion(prompt: String) async throws -> String {
            lock.withLock { asked += 1 }
            return #"{"category":"Finance","subfolder":"Receipts","confidence":0.95,"reasoning":"r"}"#
        }
    }

    private func mover(_ llm: LLMService, past: PastAnswers = .none) -> AIClassifierMover {
        let builder = ClassificationPromptBuilder()
        builder.pastAnswers = past
        let manager = FileClassificationManager(llmService: llm, promptBuilder: builder)
        manager.enableTelemetry = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
    }

    func testFiledFilesStayAndCostNothing() async throws {
        for path in filed { try file(path) }
        try file("loose.txt")
        let llm = CountingLLM()
        let (plan, report) = try await mover(llm).planWithDryRun()

        XCTAssertEqual(llm.count, 1, "only the loose file is sent")
        XCTAssertEqual(plan.map(\.fileName), ["loose.txt"])
        for path in filed {
            let row = try XCTUnwrap(report.rows.first { $0.fileName == (path as NSString).lastPathComponent })
            XCTAssertEqual(row.action, .noChange)
            XCTAssertEqual(row.proposedLocation, (path as NSString).deletingLastPathComponent)
        }
    }

    func testASecondRunSendsNothing() async throws {
        try file("one.txt", "1")
        try file("two.txt", "2")
        let llm = CountingLLM()
        let m = mover(llm)
        _ = try m.applyMoves(try await m.planWithDryRun().plan)
        XCTAssertEqual(llm.count, 2)
        let again = try await m.planWithDryRun().plan
        XCTAssertTrue(again.isEmpty)
        XCTAssertEqual(llm.count, 2)
    }

    func testAFiledFileAboutSomeoneNewIsNotHeld() async throws {
        try file("Finance/Taxes/Jamie Morgan 1099.txt", "Taxpayer: Jamie Morgan, Buffalo, NY")
        let m = mover(CountingLLM())
        let files = try await m.classifyAll()
        XCTAssertEqual(m.buildPlan(from: files).report.rows[0].action, .noChange)
        let person = KnownPerson(displayName: "Jamie Morgan", matchTokens: ["Jamie Morgan"])
        let updated = m.updatingPeople(in: files, profile: UserProfile(), knownPeople: [person])
        XCTAssertEqual(m.buildPlan(from: updated).report.rows[0].action, .noChange)
    }

    func testRecheckAsksAboutFiledFilesAgain() async throws {
        try file("Finance/Taxes/a.txt")
        let llm = CountingLLM()
        let m = mover(llm)
        m.rechecksFiledFiles = true
        let report = try await m.planWithDryRun().report
        XCTAssertEqual(report.rows[0].proposedLocation, "Finance/Receipts")
        XCTAssertEqual(llm.count, 1)
    }

    func testCorrectingAFiledFileMovesItAndTakingThatBackLeavesIt() async throws {
        try file("New-York/Finance/Taxes/a.txt")
        let m = mover(CountingLLM())
        let item = try await m.classifyAll()[0]
        let corrected = m.correcting(item, category: "Legal", subfolder: "Evidence")
        XCTAssertEqual(m.buildPlan(from: [corrected]).report.rows[0].action, .move)
        let back = m.correcting(corrected, category: "Finance", subfolder: "Taxes")
        XCTAssertEqual(m.buildPlan(from: [back]).report.rows[0].action, .noChange)
    }

    func testACorrectionThatWasNeverAppliedIsStillOffered() async throws {
        try file("Finance/Taxes/a.txt")
        let item = try await mover(CountingLLM()).classifyAll()[0]
        let label = ClassificationLabel(item: item, correctCategory: "Legal", correctSubfolder: "Evidence")
        let llm = CountingLLM()
        let report = try await mover(llm, past: PastAnswers(labels: [label], shareWithLLM: false)).planWithDryRun().report
        XCTAssertEqual(report.rows[0].proposedLocation, "Legal/Evidence")
        XCTAssertEqual(llm.count, 0)
    }

    func testMovingAFileByHandBeatsAnOldAnswer() async throws {
        try file("inbox/a.txt")
        let item = try await mover(CountingLLM()).classifyAll()[0]
        let label = ClassificationLabel(item: item, correctCategory: "Legal", correctSubfolder: "Evidence")
        try file("Finance/Taxes/a.txt")
        try fm.removeItem(at: root.appendingPathComponent("inbox"))
        let past = PastAnswers(labels: [label], shareWithLLM: false)
        let report = try await mover(CountingLLM(), past: past).planWithDryRun().report
        XCTAssertEqual(report.rows[0].action, .noChange)
    }
}
