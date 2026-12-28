import XCTest
@testable import FileOrganizerApp

/// Either copy of a duplicate can go to the Trash, but never the last one.
final class DuplicateTrashTests: XCTestCase {
    private var root: URL!
    private var trashed: [URL] = []

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("DuplicateTrash-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt"] { try write("same", to: name) }
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func write(_ text: String, to name: String) throws {
        try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    private func group() throws -> DuplicateGroup {
        try XCTUnwrap(DuplicateFinder.findDuplicates(in: [root]).first)
    }
    /// Deletes instead of trashing, so tests leave nothing in the user's Trash.
    private func trash(_ url: URL, in group: DuplicateGroup, systemFolders: SystemFolders = .current) throws {
        try DuplicateTrash.trash(url, in: group, systemFolders: systemFolders) {
            try FileManager.default.removeItem(at: $0)
            self.trashed.append($0)
        }
    }
    private func assertRefused(_ problem: DuplicateTrash.Problem, _ body: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? DuplicateTrash.Problem, problem, line: line) }
    }

    func testEitherCopyCanGoButNotBoth() throws {
        for index in 0...1 {
            try write("same", to: "a.txt"); try write("same", to: "b.txt")
            let group = try group()
            trashed = []
            try trash(group.files[index], in: group)
            XCTAssertEqual(trashed, [group.files[index]])
            assertRefused(.lastCopy) { try trash(group.files[1 - index], in: group) }
            XCTAssertTrue(FileManager.default.fileExists(atPath: group.files[1 - index].path))
        }
    }

    func testCopiesChangedSinceTheScanAreKept() throws {
        let group = try group()
        try write("edited", to: group.files[0].lastPathComponent)
        assertRefused(.changed) { try trash(group.files[0], in: group) }
        assertRefused(.lastCopy) { try trash(group.files[1], in: group) }
        XCTAssertTrue(trashed.isEmpty)
    }

    func testFilesInSystemFoldersAreKept() throws {
        let home = root.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library"), withIntermediateDirectories: true)
        try write("same", to: "home/Library/c.txt")
        let group = try group()
        let url = try XCTUnwrap(group.files.first { $0.lastPathComponent == "c.txt" })
        assertRefused(.protected) { try trash(url, in: group, systemFolders: SystemFolders(home: home)) }
    }

    func testListDropsAGroupWithOneCopyLeft() {
        let urls = ["/a", "/b", "/c"].map { URL(fileURLWithPath: $0) }
        let three = [DuplicateGroup(hash: "x", size: 1, files: urls)]
        XCTAssertEqual(three.removing(urls[0]).first?.files, Array(urls[1...]))
        XCTAssertTrue(three.removing(urls[0]).removing(urls[1]).isEmpty)
    }
}
