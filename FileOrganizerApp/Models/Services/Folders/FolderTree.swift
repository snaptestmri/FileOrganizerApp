import Foundation

/// Which folders under the organized folder are the filing structure itself.
struct FilingStructure {
    let pairs: [(category: String, subfolder: String)]
    var othersRoot = "Others"
    var regions: Set<String> = []

    enum Position { case container, filed, ordinary }

    /// Works by position, ignoring case: `[Others/person/][region/]Category/Subfolder`.
    /// Anything directly inside `Category/Subfolder` is already filed.
    func position(of components: [String]) -> Position {
        let rest = withoutPrefix(components)
        guard let category = rest.first else { return .container }
        let subfolders = pairs.filter { same($0.category, category) }.map(\.subfolder)
        guard !subfolders.isEmpty else { return .ordinary }
        guard let subfolder = rest.dropFirst().first else { return .container }
        guard subfolders.contains(where: { same($0, subfolder) }) else { return .ordinary }
        return rest.count == 2 ? .container : .filed
    }

    /// The category and subfolder of a folder that is itself `[prefix/]Category/Subfolder`.
    func filing(at components: [String]) -> (category: String, subfolder: String)? {
        let rest = Array(withoutPrefix(components))
        guard rest.count == 2 else { return nil }
        return pairs.first { same($0.category, rest[0]) && same($0.subfolder, rest[1]) }
    }

    private func withoutPrefix(_ components: [String]) -> ArraySlice<String> {
        var rest = components[...]
        if let first = rest.first, same(first, othersRoot) { rest = rest.dropFirst(2) }
        if let first = rest.first, regions.contains(where: { same($0, first) }) { rest = rest.dropFirst() }
        return rest
    }

    func isCategory(_ name: String) -> Bool { pairs.contains { same($0.category, name) } }
    func isPrefix(_ name: String) -> Bool { same(name, othersRoot) || regions.contains { same($0, name) } }

    private func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
}

/// One folder as read from disk. Hidden items are left out; packages and links are names only.
struct FolderNode {
    enum Kind { case container, protected, filed, unreadable, ordinary }

    let url: URL
    /// Path within the organized folder ("" for the organized folder itself).
    let path: String
    let kind: Kind
    var files: [URL] = []
    /// Packages and symbolic links: they travel with the folder but are never filed on their own.
    var otherNames: [String] = []
    var folders: [FolderNode] = []

    var name: String { url.lastPathComponent }
    var isEmpty: Bool { files.isEmpty && otherNames.isEmpty && folders.allSatisfy { $0.canBeTested && $0.isEmpty } }
    /// False for folders whose contents are never looked at.
    var canBeTested: Bool { kind == .ordinary || kind == .container }
    /// Files at every depth, counting a package as one.
    var fileCount: Int { files.count + otherNames.count + folders.reduce(0) { $0 + $1.fileCount } }
}

enum FolderTree {

    static func read(_ root: URL, structure: FilingStructure, systemFolders: SystemFolders = .current) -> FolderNode {
        if systemFolders.isOffLimits(root) { return FolderNode(url: root, path: "", kind: .protected) }
        return node(at: root, components: [], structure: structure, systemFolders: systemFolders)
    }

    private static func node(at url: URL, components: [String], structure: FilingStructure,
                             systemFolders: SystemFolders) -> FolderNode {
        let path = components.joined(separator: "/")
        if !components.isEmpty && (systemFolders.isFixed(url) || FileScanning.isProjectRoot(url)) {
            return FolderNode(url: url, path: path, kind: .protected)
        }
        let position = structure.position(of: components)
        if position == .filed { return FolderNode(url: url, path: path, kind: .filed) }

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isPackageKey]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else { return FolderNode(url: url, path: path, kind: .unreadable) }

        var files: [URL] = [], others: [String] = [], folders: [FolderNode] = []
        for item in items.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let values = try? item.resourceValues(forKeys: keys)
            if values?.isRegularFile == true && values?.isPackage != true {
                files.append(item)
            } else if values?.isDirectory == true && values?.isPackage != true {
                folders.append(node(at: item, components: components + [item.lastPathComponent],
                                    structure: structure, systemFolders: systemFolders))
            } else {
                others.append(item.lastPathComponent)
            }
        }
        var kind: FolderNode.Kind = position == .container ? .container : .ordinary
        // The user may have their own "India" or "Others" folder. It is part of the filing
        // structure only when filing folders are inside it.
        if kind == .container, components.count == 1, structure.isPrefix(components[0]),
           !folders.contains(where: { holdsCategories($0, structure) }) {
            kind = .ordinary
        }
        return FolderNode(url: url, path: path, kind: kind, files: files, otherNames: others, folders: folders)
    }

    /// A category folder, or a person or region folder that has one inside.
    private static func holdsCategories(_ node: FolderNode, _ structure: FilingStructure) -> Bool {
        structure.isCategory(node.name) || node.folders.contains { child in
            structure.isCategory(child.name)
                || (structure.isPrefix(child.name) && child.folders.contains { structure.isCategory($0.name) })
        }
    }
}
