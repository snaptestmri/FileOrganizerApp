import Foundation

/// Persists user profile and known-other-people list for subject/location-aware filing.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    private static let profileFileName = "file_organizer_profile.json"
    private static let knownPeopleFileName = "file_organizer_known_people.json"

    @Published var profile: UserProfile
    @Published var knownPeople: [KnownPerson] = []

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
            return old
        }
    }

    func load() {
        let profileURL = storedFile(Self.profileFileName)
        if let data = try? Data(contentsOf: profileURL),
           let decoded = try? JSONDecoder().decode(UserProfile.self, from: data) {
            profile = decoded
            profile.syncDerivedFields()
        }

        let peopleURL = storedFile(Self.knownPeopleFileName)
        if let data = try? Data(contentsOf: peopleURL),
           let decoded = try? JSONDecoder().decode([KnownPerson].self, from: data) {
            knownPeople = decoded
        }
    }

    func save() {
        profile.syncDerivedFields()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let profileURL = directory.appendingPathComponent(Self.profileFileName)
        if let data = try? JSONEncoder().encode(profile) {
            try? data.write(to: profileURL, options: .atomic)
        }

        let peopleURL = directory.appendingPathComponent(Self.knownPeopleFileName)
        if let data = try? JSONEncoder().encode(knownPeople) {
            try? data.write(to: peopleURL, options: .atomic)
        }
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
