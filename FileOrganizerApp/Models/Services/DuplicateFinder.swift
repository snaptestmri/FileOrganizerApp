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
