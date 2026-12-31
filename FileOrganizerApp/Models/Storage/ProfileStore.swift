import Foundation

/// Persists user profile and known-other-people list for subject/location-aware filing.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    private static let profileFileName = "file_organizer_profile.json"
    private static let knownPeopleFileName = "file_organizer_known_people.json"

    @Published var profile: UserProfile
    @Published var knownPeople: [KnownPerson] = []
    /// What went wrong reading or saving, for the user. Nil when all is well.
    @Published private(set) var problem: String?
    /// Files that exist but could not be read. Saving sets them aside instead of replacing them.
    private var damaged: Set<URL> = []

    /// Application Support, which no organizer run may touch.
    nonisolated static var defaultDirectory: URL { LabelStore.defaultURL.deletingLastPathComponent() }
    /// Where the files were kept before 2026-12-28. Organizing Documents could file them away.
    nonisolated static var oldDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
    }

    private let directory: URL
    private let legacyDirectory: URL

    init(directory: URL = ProfileStore.defaultDirectory, legacyDirectory: URL = ProfileStore.oldDirectory) {
        self.directory = directory
        self.legacyDirectory = legacyDirectory
        profile = UserProfile()
        profile.syncDerivedFields()
        load()
    }

    /// Update profile fields safely for SwiftUI bindings (never bind with `$store.profile.field`).
    func updateProfile(_ mutate: (inout UserProfile) -> Void) {
        var updated = profile
        mutate(&updated)
        updated.syncDerivedFields()
        profile = updated
    }

    /// Where to read `name` from. A file still in the old place is moved to the new one first,
    /// and read where it is if that fails.
    private func storedFile(_ name: String) -> URL {
        let fm = FileManager.default
        let current = directory.appendingPathComponent(name)
        let old = legacyDirectory.appendingPathComponent(name)
        guard !fm.fileExists(atPath: current.path), fm.fileExists(atPath: old.path) else { return current }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.moveItem(at: old, to: current)
            return current
        } catch {
            print("⚠️ Could not move \(name) to Application Support: \(error.localizedDescription)")
            ErrorLog.shared.record("Moving the profile to Application Support", error)
            return old
        }
    }

    func load() {
        damaged = []
        if let decoded = read(UserProfile.self, from: storedFile(Self.profileFileName)) {
            profile = decoded
            profile.syncDerivedFields()
        }
        if let decoded = read([KnownPerson].self, from: storedFile(Self.knownPeopleFileName)) {
            knownPeople = decoded
        }
        problem = damaged.isEmpty ? nil
            : "Could not read \(damaged.map(\.lastPathComponent).sorted().joined(separator: " and ")), so what it held is missing here. "
                + "The next save keeps the old file under another name."
    }

    /// Nil when there is no such file yet, or when it cannot be read, which is remembered in `damaged`.
    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch {
            damaged.insert(url)
            ErrorLog.shared.record("Reading the profile", error)
            return nil
        }
    }

    /// False when something could not be saved; `problem` then says why.
    @discardableResult
    func save() -> Bool {
        profile.syncDerivedFields()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try write(profile, to: directory.appendingPathComponent(Self.profileFileName))
            try write(knownPeople, to: directory.appendingPathComponent(Self.knownPeopleFileName))
            problem = nil
            return true
        } catch {
            problem = "Your profile could not be saved: \(error.localizedDescription)"
            ErrorLog.shared.record("Saving the profile", error)
            return false
        }
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let data = try JSONEncoder().encode(value)
        if damaged.contains(url) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let name = "\(url.deletingPathExtension().lastPathComponent).damaged-\(stamp).json"
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
            damaged.remove(url)
        }
        try data.write(to: url, options: .atomic)
    }

    func addKnownPerson(displayName: String, matchTokens: String, relationship: String? = nil, region: String? = nil) {
        let tokens = matchTokens
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        knownPeople.append(KnownPerson(
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            matchTokens: tokens,
            relationship: relationship,
            region: region?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        ))
        save()
    }

    /// Remember that `name` is not another person, so files with it are not held again.
    func ruleOutPerson(_ name: String) {
        updateProfile { $0.notOtherPeople = ($0.notOtherPeople ?? []) + [name] }
        save()
    }

    func removeKnownPerson(at offsets: IndexSet) {
        knownPeople.remove(atOffsets: offsets)
        save()
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
