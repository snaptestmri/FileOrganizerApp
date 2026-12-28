import XCTest
@testable import FileOrganizerApp

/// The profile lives in Application Support, where no organizer run can move it.
@MainActor
final class ProfileStoreTests: XCTestCase {
    private var base: URL!
    private var support: URL { base.appendingPathComponent("Support/FileOrganizerApp") }
    private var documents: URL { base.appendingPathComponent("Documents") }
    private let fm = FileManager.default

    override func setUp() async throws {
        base = fm.temporaryDirectory.appendingPathComponent("ProfileStore-\(UUID().uuidString)")
        try fm.createDirectory(at: documents, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: base) }

    private func store() -> ProfileStore { ProfileStore(directory: support, legacyDirectory: documents) }
    private func write(_ name: String, to folder: URL, fullName: String) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(UserProfile(fullName: fullName)).write(to: folder.appendingPathComponent(name))
    }

    func testDefaultLocationIsProtected() {
        XCTAssertTrue(SystemFolders.current.isOffLimits(ProfileStore.defaultDirectory))
    }

    func testSavesAndLoads() {
        let first = store()
        first.updateProfile { $0.fullName = "Alex Example" }
        first.addKnownPerson(displayName: "Sam Sample", matchTokens: "sam")
        XCTAssertEqual(store().profile.fullName, "Alex Example")
        XCTAssertEqual(store().knownPeople.map(\.displayName), ["Sam Sample"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: documents.path), [])
    }

    func testOldFilesAreBroughtOver() throws {
        try write("file_organizer_profile.json", to: documents, fullName: "Alex Example")
        try JSONEncoder().encode([KnownPerson(displayName: "Sam Sample", matchTokens: ["sam"])])
            .write(to: documents.appendingPathComponent("file_organizer_known_people.json"))
        let store = store()
        XCTAssertEqual(store.profile.fullName, "Alex Example")
        XCTAssertEqual(store.knownPeople.count, 1)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: documents.path), [])
        XCTAssertEqual(self.store().profile.fullName, "Alex Example")
    }

    func testNewerProfileIsNotReplacedByAnOldOne() throws {
        try write("file_organizer_profile.json", to: support, fullName: "New")
        try write("file_organizer_profile.json", to: documents, fullName: "Old")
        XCTAssertEqual(store().profile.fullName, "New")
        XCTAssertTrue(fm.fileExists(atPath: documents.appendingPathComponent("file_organizer_profile.json").path))
    }
}
