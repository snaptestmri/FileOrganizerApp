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
    /// System folders are skipped too, unless `root` is one whose contents belong to the user.
    /// Pass nil for `systemFolders` to only read files, as the duplicate finder does.
    static func organizableFiles(in root: URL, systemFolders: SystemFolders? = .current) -> [URL] {
        if systemFolders?.isOffLimits(root) == true { return [] }
        var out: [URL] = []
        walk(root, isRoot: true, systemFolders) { out.append($0) }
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

    private static func walk(_ dir: URL, isRoot: Bool, _ systemFolders: SystemFolders?, _ visit: (URL) -> Void) {
        if !isRoot && (systemFolders?.isFixed(dir) == true || isProjectRoot(dir)) { return }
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
                walk(item, isRoot: false, systemFolders, visit)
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
    /// `isClaimed` says which names other files in the same dry run will take.
    static func placement(of source: URL, in folder: URL, isClaimed: (URL) -> Bool = { _ in false }) -> Placement {
        let fileName = source.lastPathComponent
        let candidate = folder.appendingPathComponent(fileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: candidate.path) || isClaimed(candidate) else { return .moveTo(candidate) }
        if sameContent(source, candidate) { return .identicalExists(candidate) }

        // An earlier run may have stored the same content under a timestamped name.
        let base = (fileName as NSString).deletingPathExtension
        let siblings = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in siblings where name != fileName && name.hasPrefix(base + "_") {
            let other = folder.appendingPathComponent(name)
            if sameContent(source, other) { return .identicalExists(other) }
        }

        return .moveTo(timestamped(base, extension: (fileName as NSString).pathExtension, in: folder, isClaimed: isClaimed))
    }

    /// `base` with the time added, and a number when several files clash within one second.
    private static func timestamped(_ base: String, extension ext: String, in folder: URL, isClaimed: (URL) -> Bool) -> URL {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let suffix = ext.isEmpty ? "" : "." + ext
        var url = folder.appendingPathComponent("\(base)_\(stamp)\(suffix)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) || isClaimed(url) {
            url = folder.appendingPathComponent("\(base)_\(stamp)_\(number)\(suffix)")
            number += 1
        }
        return url
    }

    // MARK: - Whole folders

    /// Relative path of everything in `folder` at every depth, hidden items included, except .DS_Store.
    /// Nil when part of it cannot be read.
    static func contentPaths(of folder: URL) -> [String]? {
        guard let paths = try? FileManager.default.subpathsOfDirectory(atPath: folder.path) else { return nil }
        return paths.filter { ($0 as NSString).lastPathComponent != ".DS_Store" }.sorted()
    }

    /// True when both folders hold the same paths with the same contents.
    static func sameFolderContent(_ a: URL, _ b: URL) -> Bool {
        guard let paths = contentPaths(of: a), paths == contentPaths(of: b) else { return false }
        let fm = FileManager.default
        return paths.allSatisfy { path in
            let x = a.appendingPathComponent(path), y = b.appendingPathComponent(path)
            let type = (try? fm.attributesOfItem(atPath: x.path))?[.type] as? FileAttributeType
            guard let type, type == (try? fm.attributesOfItem(atPath: y.path))?[.type] as? FileAttributeType else { return false }
            switch type {
            case .typeDirectory: return true
            case .typeSymbolicLink:
                return (try? fm.destinationOfSymbolicLink(atPath: x.path)) == (try? fm.destinationOfSymbolicLink(atPath: y.path))
            default: return sameContent(x, y)
            }
        }
    }

    /// Like `placement(of:in:)`, for a folder. Folders are never merged.
    static func folderPlacement(of source: URL, in target: URL, isClaimed: (URL) -> Bool = { _ in false }) -> Placement {
        let candidate = target.appendingPathComponent(source.lastPathComponent)
        guard FileManager.default.fileExists(atPath: candidate.path) || isClaimed(candidate) else { return .moveTo(candidate) }
        if sameFolderContent(source, candidate) { return .identicalExists(candidate) }
        // The whole name keeps its dots: "App v1.2" has no extension.
        return .moveTo(timestamped(source.lastPathComponent, extension: "", in: target, isClaimed: isClaimed))
    }

    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let inner = url.standardizedFileURL.path.lowercased(), outer = folder.standardizedFileURL.path.lowercased()
        return inner == outer || inner.hasPrefix(outer + "/")
    }

    static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path
            == b.standardizedFileURL.resolvingSymlinksInPath().path
    }

    // MARK: - Tidying up

    /// Remove `folder` and its parents while they are empty (ignoring .DS_Store),
    /// never going above or removing `root`, and never removing a system folder.
    static func removeEmptyFolders(from folder: URL, upTo root: URL, systemFolders: SystemFolders = .current) {
        let fm = FileManager.default
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        var dir = folder.standardizedFileURL.resolvingSymlinksInPath()
        while dir.path.hasPrefix(rootPath + "/") {
            guard !systemFolders.isFixed(dir),
                  let contents = try? fm.contentsOfDirectory(atPath: dir.path),
                  contents.allSatisfy({ $0 == ".DS_Store" }) else { return }
            guard (try? fm.removeItem(at: dir)) != nil else { return }
            dir = dir.deletingLastPathComponent()
        }
    }
}
