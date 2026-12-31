import XCTest
@testable import FileOrganizerApp

/// A downloaded folder can bring its own move log. Undo must never let it reach outside that folder.
final class UndoSafetyTests: XCTestCase {
    private var base: URL!
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.appendingPathComponent("UndoSafety-\(UUID().uuidString)")
        root = base.appendingPathComponent("Downloaded")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try "payload".write(to: root.appendingPathComponent("a.plist"), atomically: true, encoding: .utf8)
    }
    override func tearDown() { try? fm.removeItem(at: base) }

    private func plant(from: String, to: String, sourceFolder: String? = nil) throws -> URL {
        try MoveLog(createdAt: Date(), sourceFolder: sourceFolder ?? root.path, entries: [.init(from: from, to: to)]).write(in: root)
    }

    /// The log is not offered, and undoing it anyway moves nothing.
    private func assertRefused(_ log: URL, _ outside: URL, line: UInt = #line) throws {
        XCTAssertNil(MoveLog.latest(in: root), "offered", line: line)
        let undo = try AIClassifierMover.undo(logAt: log)
        XCTAssertEqual(undo.restored, 0, line: line)
        XCTAssertEqual(undo.refused, 1, line: line)
        XCTAssertFalse(fm.fileExists(atPath: outside.path), "written outside", line: line)
    }

    func testNothingIsPutOutsideTheFolder() throws {
        let outside = base.appendingPathComponent("LaunchAgents/a.plist")
        try assertRefused(plant(from: outside.path, to: root.appendingPathComponent("a.plist").path), outside)
    }

    func testDotDotDoesNotEscape() throws {
        let log = try plant(from: "/x/../Escaped/a.plist", to: "/x/a.plist", sourceFolder: "/x")
        try assertRefused(log, base.appendingPathComponent("Escaped/a.plist"))
    }

    func testLinksDoNotEscape() throws {
        let elsewhere = base.appendingPathComponent("Elsewhere")
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: elsewhere)
        let log = try plant(from: root.appendingPathComponent("link/new/a.plist").path, to: root.appendingPathComponent("a.plist").path)
        try assertRefused(log, elsewhere.appendingPathComponent("new/a.plist"))
    }

    func testNothingIsTakenFromOutsideTheFolder() throws {
        let secret = base.appendingPathComponent("secret.txt")
        try "secret".write(to: secret, atomically: true, encoding: .utf8)
        let undo = try AIClassifierMover.undo(logAt: plant(from: root.appendingPathComponent("taken.txt").path, to: secret.path))
        XCTAssertEqual(undo.refused, 1)
        XCTAssertTrue(fm.fileExists(atPath: secret.path))
    }

    /// Someone who organizes their whole home folder: `~/Library` is inside it but still off limits.
    func testSystemFoldersAreRefusedEvenInsideTheFolder() {
        let home = fm.homeDirectoryForCurrentUser
        let log = MoveLog(createdAt: Date(), sourceFolder: home.path, entries: [])
        let inside = home.appendingPathComponent("a.plist").path
        XCTAssertFalse(log.allows(.init(from: home.appendingPathComponent("Library/LaunchAgents/a.plist").path, to: inside)))
        XCTAssertTrue(log.allows(.init(from: home.appendingPathComponent("Downloads/a.plist").path, to: inside)))
    }

    /// Every move must be one that undo can take back.
    func testNothingIsMovedOutThroughALinkedCategoryFolder() async throws {
        let elsewhere = base.appendingPathComponent("Elsewhere")
        try fm.createDirectory(at: elsewhere.appendingPathComponent("Bills"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appendingPathComponent("Finance"), withDestinationURL: elsewhere)
        let stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category":"Finance","subfolder":"Bills","confidence":0.95,"reasoning":"x"}"#
        let mover = AIClassifierMover(sourceFolder: root, classificationManager: FileClassificationManager(llmService: stub))
        try "bill".write(to: root.appendingPathComponent("bill.txt"), atomically: true, encoding: .utf8)
        let plan = try await mover.planWithDryRun().plan
        XCTAssertEqual(try mover.applyMoves(plan).results.movedFiles, 0)
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("bill.txt").path))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: elsewhere.appendingPathComponent("Bills").path), [])
    }
}
