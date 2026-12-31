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

    // MARK: - Damaged files

    private let people = "file_organizer_known_people.json"
    private func damage(_ name: String) throws {
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        try "[{\"displayName\":\"Ann\", BROKEN".write(to: support.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testDamagedFileIsKeptWhenSaving() throws {
        try damage(people)
        let store = store()
        XCTAssertNotNil(store.problem)
        XCTAssertEqual(try String(contentsOf: support.appendingPathComponent(people), encoding: .utf8).contains("BROKEN"), true, "loading changes nothing")
        store.addKnownPerson(displayName: "Sam Sample", matchTokens: "sam")
        let kept = try XCTUnwrap(fm.contentsOfDirectory(atPath: support.path).first { $0.contains("damaged") })
        XCTAssertTrue(try String(contentsOf: support.appendingPathComponent(kept), encoding: .utf8).contains("BROKEN"))
        XCTAssertNil(store.problem)
        XCTAssertEqual(self.store().knownPeople.map(\.displayName), ["Sam Sample"])
        XCTAssertNil(self.store().problem)
    }

    /// One damaged file must not touch or hide the other.
    func testOtherFileStillLoads() throws {
        try damage(people)
        try write("file_organizer_profile.json", to: support, fullName: "Alex Example")
        XCTAssertEqual(store().profile.fullName, "Alex Example")
    }

    func testFailedSaveIsReported() throws {
        try "a file, so no folder can be made here".write(to: base.appendingPathComponent("Support"), atomically: true, encoding: .utf8)
        let store = store()
        XCTAssertNil(store.problem, "nothing saved yet is not a problem")
        XCTAssertFalse(store.save())
        XCTAssertNotNil(store.problem)
    }

    func testUnreadableFileIsNotReplaced() throws {
        try write(people, to: support, fullName: "x")
        let file = support.appendingPathComponent(people)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let store = store()
        XCTAssertNotNil(store.problem)
        store.save()
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: support.path).contains { $0.contains("damaged") })
    }
}
