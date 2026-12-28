import XCTest
@testable import FileOrganizerApp

/// Undo after the window was closed, the folder renamed, or files taken away for a while (R9).
final class UndoLaterTests: XCTestCase {
    private var base: URL!
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.appendingPathComponent("UndoLater-\(UUID().uuidString)")
        root = base.appendingPathComponent("Stuff")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(at: base) }

    /// Moves `name` to Finance/Bills by a real run and returns its log.
    @discardableResult
    private func run(_ name: String) async throws -> URL {
        try name.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        let stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category":"Finance","subfolder":"Bills","confidence":0.95,"reasoning":"x"}"#
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager)
        let plan = try await mover.planWithDryRun().plan
        return try XCTUnwrap(mover.applyMoves(plan).logURL)
    }
    private func exists(_ path: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(path).path) }

    func testFinishedRunsAreOfferedNewestFirst() async throws {
        XCTAssertNil(MoveLog.latest(in: root))
        try await run("a.txt")
        try await run("b.txt")
        try AIClassifierMover.undo(logAt: XCTUnwrap(MoveLog.latest(in: root)))
        XCTAssertTrue(exists("b.txt"))
        XCTAssertFalse(exists("a.txt"))
        try AIClassifierMover.undo(logAt: XCTUnwrap(MoveLog.latest(in: root)))
        XCTAssertTrue(exists("a.txt"))
        XCTAssertNil(MoveLog.latest(in: root))
    }

    func testUndoWorksAfterTheFolderIsRenamed() async throws {
        try await run("a.txt")
        let renamed = base.appendingPathComponent("Renamed")
        try fm.moveItem(at: root, to: renamed)
        root = renamed
        let undo = try AIClassifierMover.undo(logAt: XCTUnwrap(MoveLog.latest(in: root)))
        XCTAssertEqual(undo.restored, 1)
        XCTAssertTrue(exists("a.txt"))
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("Stuff").path), "the old folder is not made again")
    }

    func testMissingFilesStayInTheLog() async throws {
        let log = try await run("a.txt")
        let away = base.appendingPathComponent("away.txt"), filed = root.appendingPathComponent("Finance/Bills/a.txt")
        try fm.moveItem(at: filed, to: away)
        XCTAssertNil(MoveLog.latest(in: root), "nothing can be undone now, so nothing is offered")
        XCTAssertEqual(try AIClassifierMover.undo(logAt: log).missing, 1)
        try fm.moveItem(at: away, to: filed)
        XCTAssertEqual(try AIClassifierMover.undo(logAt: log).restored, 1)
        XCTAssertFalse(fm.fileExists(atPath: log.path))
    }
}
