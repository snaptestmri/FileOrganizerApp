import XCTest
@testable import FileOrganizerApp

final class SystemFoldersTests: XCTestCase {

    private let fm = FileManager.default
    private var home: URL!
    private var system: SystemFolders!

    override func setUpWithError() throws {
        home = fm.temporaryDirectory.appendingPathComponent("SystemFoldersTests-\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        system = SystemFolders(home: home)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: home) }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = home.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try path.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func isFixed(_ path: String) -> Bool { system.isFixed(URL(fileURLWithPath: path)) }
    private func names(_ root: URL) -> [String] {
        FileScanning.organizableFiles(in: root, systemFolders: system).map(\.lastPathComponent).sorted()
    }

    func testMacOSFoldersAreFixed() {
        for path in ["/System", "/Library/Fonts", "/Applications", "/applications/Utilities", "/usr/bin", "/private", "/Users"] {
            XCTAssertTrue(isFixed(path), path)
        }
        XCTAssertTrue(isFixed("/Volumes/Backup"), "a mounted disk")
        XCTAssertTrue(isFixed("/Users/someone"), "another user's home")
    }

    func testHomeFoldersAreFixedByLocationNotName() {
        for path in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Library", "Library/Mail", "Music/Music"] {
            XCTAssertTrue(system.isFixed(home.appendingPathComponent(path)), path)
        }
        XCTAssertTrue(system.isFixed(home) && system.isFixed(home.deletingLastPathComponent()), "moving a parent would move them too")
        for path in ["Trips", "Documents/Trips", "Downloads/Documents", "Documents/Library"] {
            XCTAssertFalse(system.isFixed(home.appendingPathComponent(path)), path)
        }
    }

    func testCloudFoldersCanBeOrganizedButNotMoved() {
        let drive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        XCTAssertTrue(system.isFixed(drive))
        XCTAssertFalse(system.isOffLimits(drive))
        XCTAssertTrue(system.isFixed(drive.appendingPathComponent("Documents")))
        XCTAssertFalse(system.isFixed(drive.appendingPathComponent("Trips")))
        XCTAssertFalse(system.isOffLimits(home.appendingPathComponent("Library/CloudStorage/Dropbox")))
        XCTAssertTrue(system.isOffLimits(home.appendingPathComponent("Library/Mail")))
    }

    func testOrganizingHomeLeavesSystemFoldersAndTheirFilesAlone() throws {
        try make("loose.pdf", "Trips/a.pdf", "Documents/b.pdf", "Library/c.pdf")
        XCTAssertEqual(names(home), ["a.pdf", "loose.pdf"])
        let tree = FolderTree.read(home, structure: FilingStructure(pairs: []), systemFolders: system)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: tree.folders.map { ($0.name, $0.kind) }),
                       ["Documents": .protected, "Library": .protected, "Trips": .ordinary])
    }

    func testAStandardFolderCanStillBeOrganizedDirectly() throws {
        try make("Documents/b.pdf", "Documents/Trips/a.pdf")
        let documents = home.appendingPathComponent("Documents")
        XCTAssertEqual(names(documents), ["a.pdf", "b.pdf"])
        let tree = FolderTree.read(documents, structure: FilingStructure(pairs: []), systemFolders: system)
        XCTAssertEqual(tree.files.count, 1)
        XCTAssertEqual(tree.folders.map(\.kind), [.ordinary])
    }

    func testNothingInsideLibraryIsOrganizedEvenWhenChosen() throws {
        try make("Library/Mail/c.pdf")
        let mail = home.appendingPathComponent("Library/Mail")
        XCTAssertEqual(names(mail), [])
        XCTAssertTrue(FolderTree.read(mail, structure: FilingStructure(pairs: []), systemFolders: system).files.isEmpty)
    }

    func testAnEmptySystemFolderIsNotTidiedAway() throws {
        try make("Documents/x/.DS_Store")
        FileScanning.removeEmptyFolders(from: home.appendingPathComponent("Documents/x"), upTo: home, systemFolders: system)
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Documents/x").path))
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent("Documents").path))
    }

    func testTheAppUsesTheRealHome() {
        XCTAssertTrue(SystemFolders.current.isFixed(fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents")))
    }
}
