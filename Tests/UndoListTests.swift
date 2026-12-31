import XCTest
@testable import FileOrganizerApp

/// Every run that can be undone is listed, and items that could not go back are named.
final class UndoListTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("UndoList-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private func write(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    private func text(_ path: String) -> String? { try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }

    /// A finished run that moved `moves`, `minutes` after the first.
    @discardableResult
    private func run(_ moves: [(from: String, to: String)], minutes: Double, interrupted: Bool = false) throws -> URL {
        let entries = try moves.map { move -> MoveLog.Entry in
            let from = root.appendingPathComponent(move.from), to = root.appendingPathComponent(move.to)
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: from, to: to)
            return .init(from: from.path, to: to.path)
        }
        let log = MoveLog(createdAt: Date(timeIntervalSince1970: 1_800_000_000 + minutes * 60), sourceFolder: root.path, entries: entries)
        guard interrupted else { return try log.write(in: root) }
        try fm.createDirectory(at: MoveLog.directory(in: root), withIntermediateDirectories: true)
        let url = log.url(in: root, inProgress: true)
        try log.save(to: url)
        return url
    }

    func testRunsAreListedNewestFirstWithDateAndCount() throws {
        XCTAssertEqual(MoveLog.runs(in: root).count, 0)
        for name in ["a", "b", "c"] { try write(name, name) }
        try run([("a", "Finance/Bills/a"), ("b", "Finance/Bills/b")], minutes: 0)
        try run([("c", "Legal/Contracts/c")], minutes: 5, interrupted: true)
        let runs = MoveLog.runs(in: root)
        XCTAssertEqual(runs.map(\.itemCount), [1, 2])
        XCTAssertEqual(runs.map(\.wasInterrupted), [true, false])
        XCTAssertEqual(runs[1].date, Date(timeIntervalSince1970: 1_800_000_000))
        try fm.removeItem(at: root.appendingPathComponent("Finance/Bills/b"))
        XCTAssertEqual(MoveLog.runs(in: root)[1].itemCount, 1, "only what can still go back counts")
    }

    /// The reason for the list: a run that is stuck used to hide every run before it.
    func testBlockedRunDoesNotHideEarlierOnes() throws {
        try write("a", "a"); try write("b", "b")
        try run([("a", "Finance/Bills/a")], minutes: 0)
        let newer = try run([("b", "Finance/Bills/b")], minutes: 5)
        try write("b", "something else")
        let undo = try AIClassifierMover.undo(logAt: newer)
        XCTAssertEqual(undo.skipped.map(\.name), ["b"])
        XCTAssertEqual(undo.skipped.map(\.reason), [.nameTaken])
        let runs = MoveLog.runs(in: root)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(try AIClassifierMover.undo(logAt: runs[1].url).restored, 1)
        XCTAssertEqual(text("a"), "a")
    }

    /// Both runs put a file at Finance/Bills/x. The one there now belongs to the later run.
    func testOlderRunDoesNotTakeAFileOfALaterRun() throws {
        try write("one/x", "first")
        let older = try run([("one/x", "Finance/Bills/x")], minutes: 0)
        try write("two/x", "second")
        let newer = try run([("Finance/Bills/x", "Legal/Contracts/x"), ("two/x", "Finance/Bills/x")], minutes: 5)

        XCTAssertEqual(MoveLog.runs(in: root).map(\.url.lastPathComponent), [newer.lastPathComponent])
        let early = try AIClassifierMover.undo(logAt: older)
        XCTAssertEqual(early.restored, 0)
        XCTAssertEqual(early.skipped.map(\.reason), [.laterRun])
        XCTAssertEqual(text("Finance/Bills/x"), "second")

        XCTAssertEqual(try AIClassifierMover.undo(logAt: newer).restored, 2)
        XCTAssertEqual(try AIClassifierMover.undo(logAt: older).restored, 1)
        XCTAssertEqual(text("one/x"), "first")
        XCTAssertEqual(text("two/x"), "second")
    }

    func testSkippedItemsSayWhereTheyAreAndWhy() throws {
        for name in ["gone", "taken", "fine"] { try write("in/\(name)", name) }
        let log = try run(["gone", "taken", "fine"].map { ("in/\($0)", "Media/Photos/\($0)") }, minutes: 0)
        try fm.removeItem(at: root.appendingPathComponent("Media/Photos/gone"))
        try write("in/taken", "other")
        let undo = try AIClassifierMover.undo(logAt: log)
        XCTAssertEqual(undo.restored, 1)
        XCTAssertEqual(undo.missing, 1)
        XCTAssertEqual(undo.conflicts, 1)
        let taken = try XCTUnwrap(undo.skipped.first { $0.name == "taken" })
        XCTAssertEqual(taken.message, "taken: stays in Media/Photos, because another item is now at in/taken")
        XCTAssertEqual(undo.skipped.first { $0.name == "gone" }?.message, "gone: no longer in Media/Photos")
    }
}
