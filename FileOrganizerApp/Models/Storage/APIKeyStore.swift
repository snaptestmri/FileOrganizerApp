import Foundation
import Security

enum APIKey: String, CaseIterable {
    /// The names the keys had in the preferences, where older versions kept them in plain text.
    case openAI = "openai_api_key"
    case anthropic = "anthropic_api_key"
}

/// Where keys are kept. Separate so tests never touch the user's Keychain.
protocol SecretStorage {
    func read(_ name: String) throws -> String?
    /// Does not read the secret, so macOS never has to ask the user for access.
    func exists(_ name: String) -> Bool
    func write(_ value: String, for name: String) throws
    func delete(_ name: String) throws
}

/// The user's cloud service keys. They are in the Keychain, never in the preferences or a file.
final class APIKeyStore {
    /// Older versions kept keys in the preferences, under this name when they ran without an app bundle.
    static let shared = APIKeyStore(storage: KeychainStorage(),
                                    oldStores: [.standard, UserDefaults(suiteName: "FileOrganizerApp")].compactMap { $0 })

    private let storage: SecretStorage
    private let oldStores: [UserDefaults]

    init(storage: SecretStorage, oldStores: [UserDefaults] = []) {
        self.storage = storage
        self.oldStores = oldStores
    }

    func has(_ key: APIKey) -> Bool { storage.exists(key.rawValue) }

    func read(_ key: APIKey) throws -> String? {
        try storage.read(key.rawValue).flatMap { $0.isEmpty ? nil : $0 }
    }

    func save(_ value: String, for key: APIKey) throws {
        try storage.write(value, for: key.rawValue)
        forgetOldCopies(of: key)
    }

    func remove(_ key: APIKey) throws {
        try storage.delete(key.rawValue)
        forgetOldCopies(of: key)
    }

    /// Move keys out of the preferences. A plain-text copy is removed only once the Keychain gives the key back.
    func moveOldKeys() {
        for key in APIKey.allCases {
            guard let old = oldStores.lazy.compactMap({ $0.string(forKey: key.rawValue) }).first(where: { !$0.isEmpty }) else {
                forgetOldCopies(of: key)   // at most an empty value
                continue
            }
            do {
                if !has(key) {
                    try storage.write(old, for: key.rawValue)
                    guard try storage.read(key.rawValue) == old else { continue }
                }
                forgetOldCopies(of: key)
            } catch {
                ErrorLog.shared.record("Moving a key to the Keychain", error)
            }
        }
    }

    private func forgetOldCopies(of key: APIKey) {
        for store in oldStores { store.removeObject(forKey: key.rawValue) }
    }
}

struct KeychainStorage: SecretStorage {
    struct Problem: LocalizedError, CustomNSError {
        let status: OSStatus
        var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)" }
        static var errorDomain: String { "Keychain" }
        var errorCode: Int { Int(status) }
    }

    var service = "com.fileorganizer.app"

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    func read(_ name: String) throws -> String? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query(name).merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Problem(status: status) }
        return String(data: data, encoding: .utf8)
    }

    func exists(_ name: String) -> Bool {
        SecItemCopyMatching(query(name).merging([kSecReturnAttributes: true]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    func write(_ value: String, for name: String) throws {
        let data = [kSecValueData: Data(value.utf8)] as [CFString: Any]
        var status = SecItemUpdate(query(name) as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            let new = query(name).merging(data) { $1 }.merging([kSecAttrLabel: "File Organizer: \(name)"]) { $1 }
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem(status: status) }
    }

    func delete(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem(status: status) }
    }
}
