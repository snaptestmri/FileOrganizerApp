import Foundation

/// Folders macOS expects to find where they are. Recognized by location, never by name:
/// the user's own "Documents" folder inside Downloads is an ordinary folder.
struct SystemFolders {

    static let current = SystemFolders(home: FileManager.default.homeDirectoryForCurrentUser)

    /// Belong to macOS or to apps, with everything inside them.
    private let offLimits: [String]
    /// Parts of `offLimits` that hold the user's own files.
    private let cloud: [String]
    /// Stay where they are, but the user may choose one and organize its contents.
    private let fixed: [String]
    /// Every folder directly inside these is fixed: home folders, disks, cloud drives.
    private let parentsOfFixed: [String]

    init(home: URL) {
        func inHome(_ path: String) -> String { Self.key(home.appendingPathComponent(path)) }
        func absolute(_ path: String) -> String { Self.key(URL(fileURLWithPath: path)) }

        offLimits = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/etc"].map(absolute)
            + ["Library", "Applications"].map(inHome)
        cloud = ["Library/Mobile Documents", "Library/CloudStorage"].map(inHome)
        let drive = "Library/Mobile Documents/com~apple~CloudDocs/"
        fixed = ["/private", "/var", "/tmp", "/opt", "/cores"].map(absolute)
            + ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Sites",
               "Music/Music", "Music/iTunes", "Movies/TV",   // media libraries the Music and TV apps manage
               drive + "Desktop", drive + "Documents"].map(inHome)
        parentsOfFixed = ["/Users", "/Volumes"].map(absolute) + cloud
    }

    /// True when `folder` must not be moved, renamed or removed. Includes any folder that
    /// contains a system folder, because moving it would move the system folder too.
    func isFixed(_ folder: URL) -> Bool {
        let path = Self.key(folder)
        return isOffLimits(path)
            || (fixed + parentsOfFixed + offLimits).contains { Self.contains(path, $0) }
            || parentsOfFixed.contains((path as NSString).deletingLastPathComponent)
    }

    /// True when nothing in `folder` may be touched, even if the user chooses that folder.
    func isOffLimits(_ folder: URL) -> Bool { isOffLimits(Self.key(folder)) }

    private func isOffLimits(_ path: String) -> Bool {
        offLimits.contains { Self.contains($0, path) } && !cloud.contains { Self.contains($0, path) }
    }

    private static func contains(_ outer: String, _ path: String) -> Bool {
        path == outer || outer == "/" || path.hasPrefix(outer + "/")
    }

    /// Links resolved and case ignored, so every spelling of a folder compares equal.
    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
    }
}
