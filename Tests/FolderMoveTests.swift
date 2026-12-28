import XCTest
@testable import FileOrganizerApp

/// Whole folders on a real disk: plan, dry run, apply, undo and remembered choices.
final class FolderMoveTests: XCTestCase {

    private let fm = FileManager.default
    private var base: URL!
    private var root: URL!
    private var store: FolderDecisionStore!
    private var stub: StubLLMService!

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.appendingPathComponent("FolderMoveTests-\(UUID().uuidString)")
        root = base.appendingPathComponent("Inbox")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        store = FolderDecisionStore(fileURL: base.appendingPathComponent("folder-decisions.jsonl"))
        stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category": "Projects", "subfolder": "Assets", "confidence": 0.95, "reasoning": "stub"}"#
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: base) }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try path.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func mover() -> AIClassifierMover {
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager, folderDecisions: store)
    }

    private func tree() throws -> [String] {
        try XCTUnwrap(FileScanning.contentPaths(of: root)).filter { !$0.hasPrefix(".fileorganizer") }
    }

    private func exists(_ path: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(path).path) }

    // MARK: - Moving

    func testFolderMovesWholeStaysFiledAndUndoRestoresIt() async throws {
        try make("Zorblat/zorblat one.pdf", "Zorblat/zorblat two.jpg", "Zorblat/.hidden")
        let before = try tree()
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.rows.map(\.title), ["Zorblat (2 files)"])
        XCTAssertEqual(report.rows[0].proposedLocation, "Projects/Assets")
        XCTAssertEqual(report.moveSummary, "1 folder (2 files)")

        let (results, log) = try m.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 1)
        XCTAssertTrue(exists("Projects/Assets/Zorblat/.hidden"))
        XCTAssertFalse(exists("Zorblat"))

        let second = try await mover().planWithDryRun()
        XCTAssertTrue(second.plan.isEmpty, "a filed folder is not reopened")

        _ = try AIClassifierMover.undo(logAt: XCTUnwrap(log))
        XCTAssertEqual(try tree(), before)
    }

    func testInterruptedFolderMoveCanBeUndone() throws {
        try make("Projects/Assets/Zorblat/a.pdf")
        let log = MoveLog(createdAt: Date(), sourceFolder: root.path, entries: [])
        let url = log.url(in: root, inProgress: true)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try log.save(to: url)
        let entry = MoveLog.Entry(from: root.appendingPathComponent("Zorblat").path,
                                  to: root.appendingPathComponent("Projects/Assets/Zorblat").path)
        var data = try Data(contentsOf: url)
        data.append(0x0A)
        data.append(try JSONEncoder().encode(entry))
        try data.write(to: url)

        XCTAssertEqual(try AIClassifierMover.undo(logAt: url).restored, 1)
        XCTAssertTrue(exists("Zorblat/a.pdf"))
    }

    func testFolderChangedAfterTheDryRunIsSkipped() async throws {
        try make("Zorblat/zorblat one.pdf", "Zorblat/zorblat deep/two.pdf")
        let m = mover()
        let plan = try await m.planWithDryRun().plan
        try make("Zorblat/zorblat deep/new.txt")
        let (results, log) = try m.applyMoves(plan)
        XCTAssertEqual(results.skippedFiles, 1)
        XCTAssertNil(log)
        XCTAssertTrue(exists("Zorblat/zorblat deep/new.txt"))
    }

    // MARK: - Name clashes

    func testDifferentFolderWithTheSameNameIsNeverMerged() async throws {
        try make("App v1.2/one.txt", "Projects/Assets/App v1.2/two.txt")
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.rows[0].action, .moveRenamed)
        XCTAssertTrue(report.rows[0].proposedName.hasPrefix("App v1.2_"))
        _ = try m.applyMoves(plan)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Projects/Assets/App v1.2").path), ["two.txt"])
    }

    func testIdenticalFolderIsLeftInPlace() async throws {
        try make("Zorblat/a.txt")
        try fm.createDirectory(at: root.appendingPathComponent("Projects/Assets"), withIntermediateDirectories: true)
        try fm.copyItem(at: root.appendingPathComponent("Zorblat"), to: root.appendingPathComponent("Projects/Assets/Zorblat"))
        let (_, report) = try await mover().planWithDryRun()
        XCTAssertEqual(report.rows[0].action, .alreadyThere)
    }

    func testFileWithTheFoldersNameIsNotOverwritten() async throws {
        try make("Zorblat/a.txt", "Projects/Assets/Zorblat")
        let m = mover()
        _ = try m.applyMoves(try await m.planWithDryRun().plan.filter { $0.folder != nil })
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Projects/Assets/Zorblat")), "Projects/Assets/Zorblat")
    }

    func testSetIsHeldWhenOneOfItsNamesIsTaken() async throws {
        try make("Zorblat 2023/a.txt", "Zorblat 2024/b.txt", "Projects/Assets/Zorblat 2023/other.txt")
        let (plan, report) = try await mover().planWithDryRun()
        XCTAssertEqual(report.rows.map(\.kind), [.set])
        XCTAssertEqual(report.rows[0].action, .needsReview)
        XCTAssertTrue(plan.isEmpty)
    }

    func testSetMovesSideBySide() async throws {
        try make("Zorblat 2023/a.txt", "Zorblat 2024/b.txt")
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.moveSummary, "2 folders (2 files)")
        let (results, _) = try m.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 2)
        XCTAssertEqual(results.processedFiles, 2, "each folder in a set counts, as it does in movedFiles")
        XCTAssertTrue(exists("Projects/Assets/Zorblat 2023/a.txt") && exists("Projects/Assets/Zorblat 2024/b.txt"))
    }

    func testEveryFolderOfAChangedSetCountsAsSkipped() async throws {
        try make("Zorblat 2023/a.txt", "Zorblat 2024/b.txt")
        let m = mover()
        let plan = try await m.planWithDryRun().plan
        try make("Zorblat 2024/late.txt")
        let (results, _) = try m.applyMoves(plan)
        XCTAssertEqual([results.processedFiles, results.movedFiles, results.skippedFiles], [2, 0, 2])
    }

    // MARK: - Whose folder it is

    func testFolderWithANewNameIsHeldUntilAnswered() async throws {
        try make("MORGAN, JAMIE/morgan one.pdf", "MORGAN, JAMIE/morgan two.pdf")
        let m = mover()
        let files = try await m.classifyAll()
        let asked = m.buildPlan(from: files)
        XCTAssertEqual(asked.report.rows[0].action, .needsPerson)
        XCTAssertTrue(asked.plan.isEmpty)

        let jamie = KnownPerson(displayName: "Jamie Morgan", matchTokens: ["jamie morgan"])
        let answered = m.buildPlan(from: m.updatingPeople(in: files, profile: UserProfile(), knownPeople: [jamie]))
        XCTAssertEqual(answered.report.rows[0].proposedLocation, "Others/Jamie Morgan/Projects/Assets")
        XCTAssertEqual(answered.plan.first?.folder?.members.count, 1)
    }

    // MARK: - Choices

    func testUnsureFolderWaitsUntilKeptTogetherAndTheChoiceIsRemembered() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg")
        let m = mover()
        let known = try await m.classifyAll()
        let row = m.buildPlan(from: known).report.rows[0]
        XCTAssertEqual(row.action, .needsReview)
        XCTAssertTrue(m.buildPlan(from: known).plan.isEmpty)

        try m.choose(.keepTogether, for: row, category: "Personal", subfolder: "General")
        let again = m.buildPlan(from: try await m.classifyAll(reusing: known))
        XCTAssertEqual(again.report.rows[0].proposedLocation, "Personal/General")
        XCTAssertEqual(again.plan.count, 1)

        let later = try await mover().planWithDryRun()
        XCTAssertEqual(later.report.rows[0].proposedLocation, "Personal/General")
    }

    func testSortIndividuallyShowsAnOpenedRowAndKeepsOtherAnswers() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg", "loose.pdf")
        let m = mover()
        let known = try await m.classifyAll()
        let row = try XCTUnwrap(m.buildPlan(from: known).report.rows.first { $0.kind == .folder })
        try m.choose(.sortIndividually, for: row)
        var classified: [String] = []
        let files = try await m.classifyAll(reusing: known, progressCallback: { _, _, name, _ in classified.append(name) })
        XCTAssertEqual(Set(classified), ["alpha.pdf", "beta.jpg"], "loose.pdf keeps its earlier answer")
        let report = m.buildPlan(from: files).report
        XCTAssertEqual(report.rows.filter { $0.action == .opened }.map(\.fileName), ["Zorblat"])
        XCTAssertEqual(report.rows.filter { $0.kind == .file }.count, 3)
    }

    func testChoicesAreForgottenOnceTheFolderHasMoved() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg")
        let m = mover()
        let row = m.buildPlan(from: try await m.classifyAll()).report.rows[0]
        try m.choose(.keepTogether, for: row, category: "Finance", subfolder: "Taxes")
        XCTAssertEqual(store.decisions(for: root).count, 1)
        _ = try m.applyMoves(try await m.planWithDryRun().plan)
        XCTAssertTrue(store.decisions(for: root).isEmpty, "a new folder with this name must be tested afresh")
    }
}
