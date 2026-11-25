import Foundation
import CryptoKit

/// File-system rules shared by both organizers and the duplicate finder.
enum FileScanning {

    // MARK: - Which files may be touched

    /// Every regular file under `root` that an organizer may move.
    ///
    /// Skipped: hidden items (including `.fileorganizer` logs), packages such as `.app`
    /// bundles, and any subfolder that is a code project (git repo, package.json,
    /// Package.swift, .xcodeproj …). Moving single files out of those breaks them.
    static func organizableFiles(in root: URL) -> [URL] {
        var out: [URL] = []
        walk(root, isRoot: true) { out.append($0) }
        return out
    }

    /// True when `dir` is the root of a code project and must be treated as one unit.
    static func isProjectRoot(_ dir: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.contains { name in
            name == ".git"
                || ClassificationConstants.projectRootSignals.contains(name)
                || name.hasSuffix(".xcodeproj")
                || name.hasSuffix(".xcworkspace")
        }
    }

    private static func walk(_ dir: URL, isRoot: Bool, _ visit: (URL) -> Void) {
        if !isRoot && isProjectRoot(dir) { return }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return }
        for item in items {
            let v = try? item.resourceValues(forKeys: Set(keys))
            if v?.isPackage == true { continue }
            if v?.isRegularFile == true {
                visit(item)
            } else if v?.isDirectory == true {
                walk(item, isRoot: false, visit)
            }
        }
    }

    // MARK: - Content identity

    /// SHA-256 of a file's bytes, read in 1 MB chunks so large files do not fill memory.
    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            // read(upToCount:) returns nil (not empty Data) at end of file.
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func sameContent(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        guard let sa = (try? fm.attributesOfItem(atPath: a.path))?[.size] as? NSNumber,
              let sb = (try? fm.attributesOfItem(atPath: b.path))?[.size] as? NSNumber,
              sa == sb else { return false }
        guard let ha = sha256(of: a), let hb = sha256(of: b) else { return false }
        return ha == hb
    }

    // MARK: - Where a file should land

    enum Placement {
        /// Move to this URL (the original name, or a timestamped one when a different file has it).
        case moveTo(URL)
        /// A file with identical content is already here; do not make another copy.
        case identicalExists(URL)
    }

    /// Decide where `source` goes inside `folder` without overwriting anything
    /// and without creating a second copy of content that is already there.
    static func placement(of source: URL, in folder: URL) -> Placement {
        let fileName = source.lastPathComponent
        let candidate = folder.appendingPathComponent(fileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: candidate.path) else { return .moveTo(candidate) }
        if sameContent(source, candidate) { return .identicalExists(candidate) }

        // An earlier run may have stored the same content under a timestamped name.
        let base = (fileName as NSString).deletingPathExtension
        let siblings = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in siblings where name != fileName && name.hasPrefix(base + "_") {
            let other = folder.appendingPathComponent(name)
            if sameContent(source, other) { return .identicalExists(other) }
        }

        let timestamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let ext = (fileName as NSString).pathExtension
        let renamed = ext.isEmpty ? "\(base)_\(timestamp)" : "\(base)_\(timestamp).\(ext)"
        return .moveTo(folder.appendingPathComponent(renamed))
    }

    static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path
            == b.standardizedFileURL.resolvingSymlinksInPath().path
    }

    // MARK: - Tidying up

    /// Remove `folder` and its parents while they are empty (ignoring .DS_Store),
    /// never going above or removing `root`.
    static func removeEmptyFolders(from folder: URL, upTo root: URL) {
        let fm = FileManager.default
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        var dir = folder.standardizedFileURL.resolvingSymlinksInPath()
        while dir.path.hasPrefix(rootPath + "/") {
            guard let contents = try? fm.contentsOfDirectory(atPath: dir.path),
                  contents.allSatisfy({ $0 == ".DS_Store" }) else { return }
            guard (try? fm.removeItem(at: dir)) != nil else { return }
            dir = dir.deletingLastPathComponent()
        }
    }
}
