import XCTest
@testable import FileOrganizerApp

final class FolderTreeTests: XCTestCase {

    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("FolderTreeTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try path.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func testUsersOwnRegionFolderIsNotAContainer() throws {
        try make("India/map.pdf", "Texas/Finance/Taxes/w2.pdf")
        let structure = FilingStructure(pairs: ClassificationSchema.validPairs, regions: ["India", "Texas"])
        let kinds = Dictionary(uniqueKeysWithValues: FolderTree.read(root, structure: structure).folders.map { ($0.name, $0.kind) })
        XCTAssertEqual(kinds, ["India": .ordinary, "Texas": .container])
    }

    func testPositionsInTheFilingStructure() {
        let s = FilingStructure(pairs: ClassificationSchema.validPairs, regions: ["India"])
        XCTAssertEqual(s.position(of: ["finance", "taxes"]), .container)
        XCTAssertEqual(s.position(of: ["Finance", "Taxes", "2023"]), .filed)
        XCTAssertEqual(s.position(of: ["Finance", "2023"]), .ordinary)
        XCTAssertEqual(s.position(of: ["Others", "Jon", "India", "Legal", "Probate", "X"]), .filed)
        XCTAssertEqual(s.position(of: ["Trip"]), .ordinary)
    }

    func testProtectedFolderIsNotRead() throws {
        try make("app/Package.swift", "app/main.swift")
        let node = FolderTree.read(root, structure: FilingStructure(pairs: [])).folders[0]
        XCTAssertEqual(node.kind, .protected)
        XCTAssertTrue(node.files.isEmpty)
    }

    func testFolderComparisonIncludesHiddenFilesButNotDSStore() throws {
        try make("a/x.txt", "b/x.txt")
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        XCTAssertFalse(FileScanning.sameFolderContent(a, b), "same name, different text")
        try fm.removeItem(at: b)
        try fm.copyItem(at: a, to: b)
        try make("b/.DS_Store")
        XCTAssertTrue(FileScanning.sameFolderContent(a, b))
        try make("b/.hidden")
        XCTAssertFalse(FileScanning.sameFolderContent(a, b))
    }
}
