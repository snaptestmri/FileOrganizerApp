import XCTest
@testable import FileOrganizerApp

/// Keys belong in the Keychain. These tests use a stand-in, and never the user's own keys.
final class APIKeyStoreTests: XCTestCase {
    private final class Memory: SecretStorage {
        var values: [String: String] = [:]
        var fails = false
        private func check() throws { if fails { throw KeychainStorage.Problem(status: errSecAuthFailed) } }
        func read(_ name: String) throws -> String? { try check(); return values[name] }
        func exists(_ name: String) -> Bool { values[name] != nil }
        func write(_ value: String, for name: String) throws { try check(); values[name] = value }
        func delete(_ name: String) throws { try check(); values[name] = nil }
    }

    private let suite = "APIKeyStoreTests-\(UUID().uuidString)"
    private var preferences: UserDefaults!
    private let storage = Memory()
    private var store: APIKeyStore!

    override func setUp() {
        preferences = UserDefaults(suiteName: suite)
        store = APIKeyStore(storage: storage, oldStores: [preferences])
    }
    override func tearDown() { preferences.removePersistentDomain(forName: suite) }

    func testOldKeysMoveOutOfThePreferences() throws {
        preferences.set("made-up-1", forKey: "openai_api_key")
        store.moveOldKeys()
        XCTAssertEqual(try store.read(.openAI), "made-up-1")
        XCTAssertNil(preferences.string(forKey: "openai_api_key"))
        XCTAssertFalse(store.has(.anthropic))
    }

    func testAKeyThatCannotBeMovedIsNotLost() {
        preferences.set("made-up-1", forKey: "openai_api_key")
        storage.fails = true
        store.moveOldKeys()
        XCTAssertEqual(preferences.string(forKey: "openai_api_key"), "made-up-1")
    }

    func testANewerKeyIsNotReplacedByAnOldCopy() throws {
        try store.save("newer", for: .anthropic)
        preferences.set("older", forKey: "anthropic_api_key")
        store.moveOldKeys()
        XCTAssertEqual(try store.read(.anthropic), "newer")
        XCTAssertNil(preferences.string(forKey: "anthropic_api_key"))
    }

    func testRemovingAKeyLeavesNoCopy() throws {
        try store.save("made-up-1", for: .openAI)
        preferences.set("made-up-1", forKey: "openai_api_key")
        try store.remove(.openAI)
        XCTAssertFalse(store.has(.openAI))
        XCTAssertNil(preferences.string(forKey: "openai_api_key"))
    }

    /// The real Keychain, with an entry of its own that is removed again.
    func testKeychainKeepsReplacesAndRemoves() throws {
        let keychain = KeychainStorage(service: "FileOrganizerAppTests-\(UUID().uuidString)")
        defer { try? keychain.delete("test") }
        do { try keychain.write("one", for: "test") } catch { throw XCTSkip("No usable Keychain here: \(error.localizedDescription)") }
        XCTAssertTrue(keychain.exists("test"))
        try keychain.write("two", for: "test")
        XCTAssertEqual(try keychain.read("test"), "two")
        try keychain.delete("test")
        XCTAssertFalse(keychain.exists("test"))
        XCTAssertNil(try keychain.read("test"))
    }
}
