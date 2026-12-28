import XCTest
@testable import FileOrganizerApp

/// Name clashes and stopping a run.
final class RunReliabilityTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("RunReliability-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private func put(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    private func mover(delay: TimeInterval = 0) -> AIClassifierMover {
        let stub = StubLLMService.fast()
        stub.delay = delay
        stub.fixedResponse = #"{"category":"Finance","subfolder":"Bills","confidence":0.95,"reasoning":"x"}"#
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager)
    }

    func testDifferentFilesWithOneNameAllMove() async throws {
        let folders = ["Career", "Finance", "Legal", "Media", "Personal"]
        for folder in folders { try put("\(folder)/invoice.txt", "from \(folder)") }
        let mover = mover()
        let (plan, report) = try await mover.planWithDryRun()
        XCTAssertEqual(Set(report.rows.map(\.proposedName)).count, folders.count, "the dry run shows different names")

        let (results, log) = try mover.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, folders.count)
        XCTAssertEqual(results.errorFiles, 0)
        let bills = root.appendingPathComponent("Finance/Bills")
        let texts = try fm.contentsOfDirectory(at: bills, includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }
        XCTAssertEqual(Set(texts), Set(folders.map { "from \($0)" }))

        XCTAssertEqual(try AIClassifierMover.undo(logAt: XCTUnwrap(log)).restored, folders.count)
        for folder in folders {
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("\(folder)/invoice.txt"), encoding: .utf8), "from \(folder)")
        }
    }

    func testDifferentFoldersWithOneNameGetDifferentNames() throws {
        let target = root.appendingPathComponent("Target")
        try put("Target/App v1.2/a.txt", "0")
        for i in 1...3 {
            try put("\(i)/App v1.2/a.txt", "\(i)")
            let source = root.appendingPathComponent("\(i)/App v1.2")
            guard case .moveTo(let url) = FileScanning.folderPlacement(of: source, in: target) else { return XCTFail("not identical") }
            XCTAssertTrue(url.lastPathComponent.hasPrefix("App v1.2_"))
            try fm.moveItem(at: source, to: url)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: target.path).count, 4)
    }

    /// Stopping must throw, however few items there are. Otherwise a dry run full of failures appears.
    private func assertStops(line: UInt = #line) async throws {
        let mover = mover(delay: 5)
        let task = Task { try await mover.classifyAll() }
        try await Task.sleep(nanoseconds: 200_000_000)
        let stopped = Date()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("a stopped run returned a result", line: line)
        } catch { XCTAssertTrue(error is CancellationError, "\(error)", line: line) }
        XCTAssertLessThan(Date().timeIntervalSince(stopped), 2, "requests under way are cancelled too", line: line)
    }

    func testStopDuringTheOnlyBatch() async throws {
        for i in 0..<3 { try put("note\(i)a.txt", "\(i)") }
        try await assertStops()
    }

    func testStopDuringTheOnlyFolder() async throws {
        try put("Zorblat/zorblat one.txt", "1")
        try put("Zorblat/zorblat two.txt", "2")
        try await assertStops()
    }
}
