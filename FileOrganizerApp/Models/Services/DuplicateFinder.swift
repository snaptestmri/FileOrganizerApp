import Foundation

struct DuplicateGroup: Identifiable {
    var id: String { hash }
    let hash: String
    let size: Int64
    let files: [URL]
}

/// Finds files with identical content across one or more folders (e.g. Documents and Downloads).
///
/// Searches every subfolder, but skips hidden items, `.app` bundles and code projects
/// (git repos, node_modules owners …) whose identical licence/config files are expected.
enum DuplicateFinder {

    static func findDuplicates(
        in roots: [URL],
        progress: (_ done: Int, _ total: Int, _ current: URL) -> Void = { _, _, _ in },
        isCancelled: () -> Bool = { false }
    ) -> [DuplicateGroup] {
        // 1. Collect files once, even if one chosen folder sits inside another.
        var seen = Set<String>()
        var files: [URL] = []
        for root in roots {
            for url in FileScanning.organizableFiles(in: root, systemFolders: nil) {
                let key = url.standardizedFileURL.resolvingSymlinksInPath().path
                if seen.insert(key).inserted { files.append(url) }
            }
        }

        // 2. Only files that share a size can be duplicates; hash just those.
        var bySize: [Int64: [URL]] = [:]
        for url in files {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0 ?? 0) } ?? 0
            if size > 0 { bySize[size, default: []].append(url) }
        }
        let candidates = bySize.filter { $0.value.count > 1 }
        let total = candidates.values.reduce(0) { $0 + $1.count }

        // 3. Hash candidates and group by content.
        var groups: [DuplicateGroup] = []
        var done = 0
        for (size, sameSize) in candidates {
            var byHash: [String: [URL]] = [:]
            for url in sameSize {
                if isCancelled() { return groups }
                done += 1
                progress(done, total, url)
                if let hash = FileScanning.sha256(of: url) { byHash[hash, default: []].append(url) }
            }
            for (hash, urls) in byHash where urls.count > 1 {
                groups.append(DuplicateGroup(hash: hash, size: size, files: urls.sorted { $0.path < $1.path }))
            }
        }
        return groups.sorted { $0.size * Int64($0.files.count - 1) > $1.size * Int64($1.files.count - 1) }
    }
}

/// Moves one copy of a duplicate to the Trash, never the last one.
enum DuplicateTrash {
    enum Problem: LocalizedError, Equatable {
        case protected, changed, lastCopy

        var errorDescription: String? {
            switch self {
            case .protected: return "This file is in a folder that belongs to macOS or an app, so it was left alone."
            case .changed: return "This file was changed, moved or deleted since the scan. Scan again to see what is there now."
            case .lastCopy: return "No other identical copy is left, so this one was kept."
            }
        }
    }

    /// Reads the files again first: the scan may be old, and the user may have changed a copy since.
    static func trash(
        _ url: URL,
        in group: DuplicateGroup,
        systemFolders: SystemFolders = .current,
        moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        guard !systemFolders.isOffLimits(url) else { throw Problem.protected }
        guard FileScanning.sha256(of: url) == group.hash else { throw Problem.changed }
        guard group.files.contains(where: { $0 != url && FileScanning.sha256(of: $0) == group.hash }) else {
            throw Problem.lastCopy
        }
        try moveToTrash(url)
    }
}

extension Array where Element == DuplicateGroup {
    /// The groups without `url`. A file with no other copy is no longer a duplicate, so its group goes too.
    func removing(_ url: URL) -> [DuplicateGroup] {
        map { DuplicateGroup(hash: $0.hash, size: $0.size, files: $0.files.filter { $0 != url }) }
            .filter { $0.files.count > 1 }
    }
}
