import XCTest
@testable import FileOrganizerApp

final class FolderDecisionStoreTests: XCTestCase {

    private let root = URL(fileURLWithPath: "/tmp/inbox")
    private var store: FolderDecisionStore!

    override func setUp() {
        store = FolderDecisionStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("decisions-\(UUID().uuidString).jsonl"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: store.fileURL) }

    private func decision(_ path: String, _ choice: FolderChoice?, root other: URL? = nil) -> FolderDecision {
        FolderDecision(root: FolderDecisionStore.key(for: other ?? root), path: path, choice: choice)
    }

    func testLatestChoiceForThisRootWins() throws {
        try store.record([decision("A", .keepTogether), decision("B", .leaveInPlace)])
        try store.record([decision("A", .sortIndividually), decision("B", nil),
                          decision("A", .leaveInPlace, root: URL(fileURLWithPath: "/tmp/other"))])
        let saved = store.decisions(for: root)
        XCTAssertEqual(saved["A"]?.choice, .sortIndividually)
        XCTAssertNil(saved["B"], "a cleared choice is gone")
    }

    func testBadLinesAreSkipped() throws {
        try "not json\n".write(to: store.fileURL, atomically: true, encoding: .utf8)
        try store.record([decision("A", .leaveInPlace)])
        XCTAssertEqual(store.decisions(for: root)["A"]?.choice, .leaveInPlace)
    }
}
