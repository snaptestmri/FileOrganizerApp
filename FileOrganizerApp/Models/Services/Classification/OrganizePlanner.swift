import Foundation

/// Builds full organize destinations (domain + subject + location paths).
enum OrganizePlanner {

    static func plan(
        metadata: FileMetadata,
        classification: ClassificationResult,
        profile: UserProfile,
        knownPeople: [KnownPerson] = []
    ) -> OrganizeDestination {
        let subject = SubjectResolver(profile: profile, knownPeople: knownPeople).resolve(metadata)
        let location = LocationResolver(profile: profile, knownPeople: knownPeople).resolve(metadata, subject: subject)
        return OrganizeDestination(
            classification: classification,
            subject: subject,
            location: location
        )
    }

    /// Destination for a whole folder. Person and region come from the folder name; when it has
    /// neither, from the one that at least 80% of the loose files' names point to.
    static func planFolder(
        metadata: FileMetadata,
        looseFileNames: [String],
        classification: ClassificationResult,
        profile: UserProfile,
        knownPeople: [KnownPerson] = []
    ) -> OrganizeDestination {
        let subjects = SubjectResolver(profile: profile, knownPeople: knownPeople)
        let locations = LocationResolver(profile: profile, knownPeople: knownPeople)
        let nameOnly = FileMetadata.folder(named: metadata.fileName, preview: nil)
        let fileMetadata = looseFileNames.map { FileMetadata.folder(named: $0, preview: nil) }

        func shared<T>(_ all: [T], _ key: (T) -> String?) -> T? {
            let groups = Dictionary(grouping: all.filter { key($0) != nil }, by: { key($0)! })
            guard let biggest = groups.values.max(by: { $0.count < $1.count }),
                  Double(biggest.count) >= Double(all.count) * 0.8 else { return nil }
            return biggest[0]
        }

        var subject = subjects.resolve(nameOnly)
        if subject.ownership == .unknown, subject.suggestedName == nil,
           let fromFiles = shared(fileMetadata.map(subjects.resolve), { $0.ownership == .other ? $0.subjectSlug : $0.suggestedName }) {
            subject = fromFiles
        }
        var location = locations.resolve(nameOnly, subject: subject)
        if location.detectedRegionSlug == nil,
           let fromFiles = shared(fileMetadata.map { locations.resolve($0, subject: subject) }, \.detectedRegionSlug) {
            location = fromFiles
        }
        return OrganizeDestination(classification: classification, subject: subject, location: location)
    }

    static func targetFolderURL(
        base: URL,
        destination: OrganizeDestination,
        profile: UserProfile
    ) -> URL {
        let relative = destination.relativePath(profile: profile)
        var url = base
        for component in relative.split(separator: "/") where !component.isEmpty {
            url = url.appendingPathComponent(String(component))
        }
        return url
    }
}
