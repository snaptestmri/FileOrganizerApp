# Folder Bundles Implementation Plan (Release 1: AI organizer)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The AI organizer keeps a folder whole until its contents have different themes, and the user can override that for any folder in the dry run.

**Architecture:** Read the organized folder into a tree, test each folder from the deepest up, and move the highest folders that pass as single items. A whole folder is a `PlannedMove` with a `FolderMove` attached, so the existing dry run, move log and undo keep working. Rules settle clear cases; anything unsure stays put until the user chooses.

**Tech Stack:** Swift 5.9, SwiftUI, Swift Package Manager, XCTest. No new dependencies.

**Spec:** `FileOrganizerApp/Docs/Architecture/FOLDER_BUNDLE_DESIGN.md`

---

## Scope

This plan covers phases 1 and 2 of the spec, which ship together. Two later plans follow, each written against the code as it stands then:

- **Phase 3, LLM theme test:** a second `ThemeJudge` and labelled example folders. Until then, many folders with specific names will be unsure and wait for the user.
- **Phase 4, keyword organizer:** moves `MoveLog`, `MoveJournal` and undo into a shared file, then adds folder handling. **The keyword organizer does not change in this plan.**

## Before starting

- Base commit: `12e8e0c`. The code below was built and tested on top of it, one commit per task. If the files have changed since, apply each diff by hand and keep the newer code.
- Create a branch: `git switch -c folder-bundles`
- `FileOrganizerApp.xcodeproj` is out of date and does not list recent files. Build with `swift build`, not Xcode's project file.
- `swift test --filter X` prints a lot of classifier logging. Look for the `Executed N tests` line.

## Files

| File | Responsibility | Task |
|---|---|---|
| `Models/Services/Folders/NumberedName.swift` | Split a name into stem and number | 1 |
| `Models/Services/Folders/FolderTree.swift` | Read folders and label each one | 2 |
| `Models/Services/FileScanning.swift` | Compare folders, find a free name | 2 |
| `Models/Services/Folders/ThemeJudge.swift` | Decide one theme, different or unsure | 3 |
| `Models/Services/Folders/FolderDecisionStore.swift` | Save the user's choices | 4 |
| `Models/Services/Folders/FolderPlanner.swift` | Choose which folders stay whole | 5 |
| `Models/Core/FileMetadata.swift` | Describe a folder to the classifier | 6 |
| `Models/Services/Classification/OrganizePlanner.swift` | Person, region and place for a folder | 6 |
| `Models/Services/AIClassifierMover.swift`, `Models/Services/DryRun.swift` | Plan, show, move and undo folders | 7 |
| `Views/DryRunListView.swift`, `Views/AIClassificationView.swift` | The three choices | 8 |

Paths are inside `FileOrganizerApp/`. Diffs are `git diff` output: remove lines starting with `-` and add lines starting with `+`.

---

### Task 1: Numbered folder names

Splits names such as `Course Week 2` and `Taxes 2024` into a stem and a number. Folders with the same stem form one set.

**Files:**
- Create: `FileOrganizerApp/Models/Services/Folders/NumberedName.swift`
- Test: `Tests/NumberedNameTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/NumberedNameTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

final class NumberedNameTests: XCTestCase {

    private func stem(_ name: String) -> String? { NumberedName(name)?.stem }

    func testMarkersAndYearsShareAStem() {
        XCTAssertEqual(stem("Course Week 1"), "course")
        XCTAssertEqual(stem("course week 02"), "course")
        XCTAssertEqual(stem("Taxes 2023"), stem("Taxes 2024"))
        XCTAssertEqual(stem("Smith (Part 1)"), "smith")
        XCTAssertNotEqual(stem("Smith Part 1"), stem("Jones Part 2"))
    }

    func testBareNames() {
        XCTAssertEqual(NumberedName("Disc 1")?.isBare, true)
        XCTAssertEqual(NumberedName("2023")?.isBare, true)
        XCTAssertEqual(NumberedName("Taxes 2023")?.isBare, false)
    }

    func testNamesWithoutATrailingNumber() {
        XCTAssertNil(NumberedName("Photos"))
        XCTAssertNil(NumberedName("2023 Taxes"))
        XCTAssertNil(NumberedName(""))
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `cannot find 'NumberedName' in scope`

- [ ] **Step 3: Implement**

Create `FileOrganizerApp/Models/Services/Folders/NumberedName.swift`:

```swift
import Foundation

/// A folder or file name split into its stem and trailing number: "Course Week 2" → "course", 2.
/// Names with the same `stem` belong to one numbered set.
struct NumberedName: Equatable {
    /// Lowercase name without the number and without a marker such as "part" or "disc".
    let stem: String
    let number: Int
    /// True for "2023" or "Disc 1": without its parent's name, the folder means nothing.
    var isBare: Bool { stem.isEmpty }

    private static let markers: Set<String> = [
        "part", "disc", "disk", "cd", "vol", "volume", "chapter", "week", "module"
    ]
    private static let separators = CharacterSet(charactersIn: " _-.,#()[]")

    /// Nil when `name` does not end in a number.
    init?(_ name: String) {
        let trimmed = name.lowercased().trimmingCharacters(in: Self.separators)
        let digits = String(trimmed.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard let number = Int(digits) else { return nil }
        var rest = String(trimmed.dropLast(digits.count)).trimmingCharacters(in: Self.separators)
        let lastWord = rest.components(separatedBy: Self.separators).last ?? ""
        if Self.markers.contains(lastWord) {
            rest = String(rest.dropLast(lastWord.count)).trimmingCharacters(in: Self.separators)
        }
        self.stem = rest
        self.number = number
    }
}
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter NumberedNameTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/Folders/NumberedName.swift Tests/NumberedNameTests.swift
git commit -m "Recognize numbered folder names"
```

---

### Task 2: Folder tree and whole-folder comparison

`FolderTree.read` reads the disk once and labels each folder: container, protected, filed, unreadable or ordinary. `FileScanning` learns to compare folders and to pick a free name without merging.

**Files:**
- Modify: `FileOrganizerApp/Models/Services/FileScanning.swift`
- Create: `FileOrganizerApp/Models/Services/Folders/FolderTree.swift`
- Test: `Tests/FolderTreeTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/FolderTreeTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

final class FolderTreeTests: XCTestCase {

    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("FolderTreeTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try path.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func testUsersOwnRegionFolderIsNotAContainer() throws {
        try make("India/map.pdf", "Texas/Finance/Taxes/w2.pdf")
        let structure = FilingStructure(pairs: ClassificationSchema.validPairs, regions: ["India", "Texas"])
        let kinds = Dictionary(uniqueKeysWithValues: FolderTree.read(root, structure: structure).folders.map { ($0.name, $0.kind) })
        XCTAssertEqual(kinds, ["India": .ordinary, "Texas": .container])
    }

    func testPositionsInTheFilingStructure() {
        let s = FilingStructure(pairs: ClassificationSchema.validPairs, regions: ["India"])
        XCTAssertEqual(s.position(of: ["finance", "taxes"]), .container)
        XCTAssertEqual(s.position(of: ["Finance", "Taxes", "2023"]), .filed)
        XCTAssertEqual(s.position(of: ["Finance", "2023"]), .ordinary)
        XCTAssertEqual(s.position(of: ["Others", "Jon", "India", "Legal", "Probate", "X"]), .filed)
        XCTAssertEqual(s.position(of: ["Trip"]), .ordinary)
    }

    func testProtectedFolderIsNotRead() throws {
        try make("app/Package.swift", "app/main.swift")
        let node = FolderTree.read(root, structure: FilingStructure(pairs: [])).folders[0]
        XCTAssertEqual(node.kind, .protected)
        XCTAssertTrue(node.files.isEmpty)
    }

    func testFolderComparisonIncludesHiddenFilesButNotDSStore() throws {
        try make("a/x.txt", "b/x.txt")
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        XCTAssertFalse(FileScanning.sameFolderContent(a, b), "same name, different text")
        try fm.removeItem(at: b)
        try fm.copyItem(at: a, to: b)
        try make("b/.DS_Store")
        XCTAssertTrue(FileScanning.sameFolderContent(a, b))
        try make("b/.hidden")
        XCTAssertFalse(FileScanning.sameFolderContent(a, b))
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `cannot find 'FilingStructure' in scope`

- [ ] **Step 3: Implement**

Modify `FileOrganizerApp/Models/Services/FileScanning.swift`:

```diff
--- a/FileOrganizerApp/Models/Services/FileScanning.swift
+++ b/FileOrganizerApp/Models/Services/FileScanning.swift
@@ -106,6 +106,51 @@ enum FileScanning {
         return .moveTo(folder.appendingPathComponent(renamed))
     }
 
+    // MARK: - Whole folders
+
+    /// Relative path of everything in `folder` at every depth, hidden items included, except .DS_Store.
+    /// Nil when part of it cannot be read.
+    static func contentPaths(of folder: URL) -> [String]? {
+        guard let paths = try? FileManager.default.subpathsOfDirectory(atPath: folder.path) else { return nil }
+        return paths.filter { ($0 as NSString).lastPathComponent != ".DS_Store" }.sorted()
+    }
+
+    /// True when both folders hold the same paths with the same contents.
+    static func sameFolderContent(_ a: URL, _ b: URL) -> Bool {
+        guard let paths = contentPaths(of: a), paths == contentPaths(of: b) else { return false }
+        let fm = FileManager.default
+        return paths.allSatisfy { path in
+            let x = a.appendingPathComponent(path), y = b.appendingPathComponent(path)
+            let type = (try? fm.attributesOfItem(atPath: x.path))?[.type] as? FileAttributeType
+            guard let type, type == (try? fm.attributesOfItem(atPath: y.path))?[.type] as? FileAttributeType else { return false }
+            switch type {
+            case .typeDirectory: return true
+            case .typeSymbolicLink:
+                return (try? fm.destinationOfSymbolicLink(atPath: x.path)) == (try? fm.destinationOfSymbolicLink(atPath: y.path))
+            default: return sameContent(x, y)
+            }
+        }
+    }
+
+    /// Like `placement(of:in:)`, for a folder. Folders are never merged.
+    static func folderPlacement(of source: URL, in target: URL) -> Placement {
+        let candidate = target.appendingPathComponent(source.lastPathComponent)
+        guard FileManager.default.fileExists(atPath: candidate.path) else { return .moveTo(candidate) }
+        if sameFolderContent(source, candidate) { return .identicalExists(candidate) }
+        return .moveTo(timestamped(source, in: target))
+    }
+
+    /// The whole name keeps its dots: "App v1.2" has no extension.
+    static func timestamped(_ folder: URL, in target: URL) -> URL {
+        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
+        return target.appendingPathComponent("\(folder.lastPathComponent)_\(stamp)")
+    }
+
+    static func isInside(_ url: URL, _ folder: URL) -> Bool {
+        let inner = url.standardizedFileURL.path.lowercased(), outer = folder.standardizedFileURL.path.lowercased()
+        return inner == outer || inner.hasPrefix(outer + "/")
+    }
+
     static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
         a.standardizedFileURL.resolvingSymlinksInPath().path
             == b.standardizedFileURL.resolvingSymlinksInPath().path
```

Create `FileOrganizerApp/Models/Services/Folders/FolderTree.swift`:

```swift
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
        var rest = components[...]
        if let first = rest.first, same(first, othersRoot) { rest = rest.dropFirst(2) }
        if let first = rest.first, regions.contains(where: { same($0, first) }) { rest = rest.dropFirst() }
        guard let category = rest.first else { return .container }
        let subfolders = pairs.filter { same($0.category, category) }.map(\.subfolder)
        guard !subfolders.isEmpty else { return .ordinary }
        guard let subfolder = rest.dropFirst().first else { return .container }
        guard subfolders.contains(where: { same($0, subfolder) }) else { return .ordinary }
        return rest.count == 2 ? .container : .filed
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

    static func read(_ root: URL, structure: FilingStructure) -> FolderNode {
        node(at: root, components: [], structure: structure)
    }

    private static func node(at url: URL, components: [String], structure: FilingStructure) -> FolderNode {
        let path = components.joined(separator: "/")
        if !components.isEmpty && FileScanning.isProjectRoot(url) {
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
                folders.append(node(at: item, components: components + [item.lastPathComponent], structure: structure))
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
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter FolderTreeTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/FileScanning.swift FileOrganizerApp/Models/Services/Folders/FolderTree.swift Tests/FolderTreeTests.swift
git commit -m "Read folders as a tree and compare whole folders"
```

---

### Task 3: Theme rules

`ThemeJudge` is a protocol so that the LLM judge can be added later. The rules settle clear cases only; everything else is unsure.

**Files:**
- Create: `FileOrganizerApp/Models/Services/Folders/ThemeJudge.swift`
- Test: `Tests/ThemeRulesTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/ThemeRulesTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

final class ThemeRulesTests: XCTestCase {

    private func verdict(_ folder: String, _ names: [String], folders: [String] = []) async -> ThemeResult.Verdict {
        let items = names.map { ThemeItem(name: $0, intent: FileMetadata.detectIntent(in: $0, treatAsFilename: true)) }
            + folders.map { ThemeItem(name: $0, isFolder: true) }
        return await RuleThemeJudge().judge(ThemeQuestion(folderName: folder, items: items)).verdict
    }

    func testClearlyOneTheme() async {
        let single = await verdict("Smith v Jones", ["complaint.pdf"])
        let run = await verdict("Misc", ["scan_001.pdf", "scan_002.pdf", "scan_003.jpg"])
        let page = await verdict("Saved", ["Article.html"], folders: ["Article_files"])
        let word = await verdict("Japan Trip", ["japan hotel.pdf", "japan budget.xlsx", "Japan map.png"])
        let intent = await verdict("Stuff", ["invoice march.pdf", "acme invoice.pdf"])
        XCTAssertEqual([single, run, page, word, intent], Array(repeating: .oneTheme, count: 5))
    }

    func testGenericNameWithTwoClearThemesIsSplit() async {
        let mixed = await verdict("New Folder 2", ["invoice a.pdf", "invoice b.pdf", "visa form.pdf", "passport visa.pdf"])
        XCTAssertEqual(mixed, .differentThemes)
    }

    func testSpecificNameIsNeverSplitByRules() async {
        let named = await verdict("Japan Trip", ["invoice a.pdf", "invoice b.pdf", "visa form.pdf", "passport visa.pdf"])
        XCTAssertEqual(named, .unsure)
    }

    func testFileTypesAloneNeverSplit() async {
        let types = await verdict("Misc", ["alpha.pdf", "beta.jpg", "gamma.xlsx", "delta.mp3"])
        XCTAssertEqual(types, .unsure)
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `cannot find 'ThemeItem' in scope`

- [ ] **Step 3: Implement**

Create `FileOrganizerApp/Models/Services/Folders/ThemeJudge.swift`:

```swift
import Foundation

/// One thing directly inside a folder, as the theme test sees it.
struct ThemeItem: Equatable {
    let name: String
    var isFolder = false
    var intent: String? = nil
}

struct ThemeQuestion {
    let folderName: String
    /// Names of the folders above it, outermost first, within the organized folder.
    var parentNames: [String] = []
    let items: [ThemeItem]
}

struct ThemeResult: Equatable {
    enum Verdict: String, Codable { case oneTheme, differentThemes, unsure }
    let verdict: Verdict
    var themes: [String] = []
    let reason: String
}

/// Decides whether a folder's contents serve one purpose.
protocol ThemeJudge {
    func judge(_ question: ThemeQuestion) async -> ThemeResult
}

/// Settles only clear cases, from names alone. File types are never a reason to split.
struct RuleThemeJudge: ThemeJudge {

    func judge(_ question: ThemeQuestion) async -> ThemeResult {
        let same = sharedTheme(question)
        let different = differentThemes(question)
        switch (same, different) {
        case (let theme?, nil):
            return ThemeResult(verdict: .oneTheme, themes: [theme], reason: "contents share a theme: \(theme)")
        case (nil, let themes?):
            return ThemeResult(verdict: .differentThemes, themes: themes,
                               reason: "different themes: \(themes.joined(separator: ", "))")
        default:
            return ThemeResult(verdict: .unsure, reason: "not sure the contents belong together")
        }
    }

    private func sharedTheme(_ q: ThemeQuestion) -> String? {
        guard !q.items.isEmpty else { return nil }
        if q.items.count == 1 { return q.folderName }
        if isNumberedRun(q.items) || isSavedWebPage(q.items) { return q.folderName }
        if !Self.isGeneric(q.folderName) {
            let needed = Double(q.items.count) * 0.8
            for word in PastAnswers.words(in: q.folderName).sorted() {
                let hits = q.items.filter { PastAnswers.words(in: $0.name).contains(word) }.count
                if Double(hits) >= needed { return word }
            }
        }
        if let intent = q.items[0].intent, q.items.allSatisfy({ $0.intent == intent }) {
            return Self.readable(intent)
        }
        return nil
    }

    private func differentThemes(_ q: ThemeQuestion) -> [String]? {
        guard Self.isGeneric(q.folderName) else { return nil }
        let counts = Dictionary(grouping: q.items.compactMap(\.intent), by: { $0 }).filter { $0.value.count >= 2 }
        return counts.count >= 2 ? counts.keys.sorted().map(Self.readable) : nil
    }

    private func isNumberedRun(_ items: [ThemeItem]) -> Bool {
        let names = items.map { NumberedName($0.isFolder ? $0.name : ($0.name as NSString).deletingPathExtension) }
        guard let first = names.first, let stem = first?.stem else { return false }
        return names.allSatisfy { $0?.stem == stem }
    }

    /// "Article.html" next to "Article_files".
    private func isSavedWebPage(_ items: [ThemeItem]) -> Bool {
        guard items.count == 2, let page = items.first(where: { !$0.isFolder }),
              let assets = items.first(where: \.isFolder) else { return false }
        let name = page.name as NSString
        return ["html", "htm"].contains(name.pathExtension.lowercased())
            && assets.name == name.deletingPathExtension + "_files"
    }

    static func readable(_ intent: String) -> String { intent.replacingOccurrences(of: "_", with: " ") }

    /// True for names like "Misc" or "New Folder 2" that say nothing about the contents.
    static func isGeneric(_ name: String) -> Bool {
        let base = name.lowercased()
            .trimmingCharacters(in: CharacterSet.decimalDigits.union(CharacterSet(charactersIn: " _-()")))
        return genericNames.contains(base)
    }

    private static let genericNames: Set<String> = [
        "", "misc", "miscellaneous", "stuff", "new folder", "untitled folder", "untitled", "folder",
        "files", "documents", "downloads", "desktop", "old desktop", "old", "backup", "backups",
        "temp", "tmp", "random", "other", "unsorted", "to sort", "archive"
    ]
}
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter ThemeRulesTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/Folders/ThemeJudge.swift Tests/ThemeRulesTests.swift
git commit -m "Judge by rules whether a folder has one theme"
```

---

### Task 4: Remembered choices

An append-only JSON Lines file, in the style of `LabelStore`. The latest line for a folder wins.

**Files:**
- Create: `FileOrganizerApp/Models/Services/Folders/FolderDecisionStore.swift`
- Test: `Tests/FolderDecisionStoreTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/FolderDecisionStoreTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

final class FolderDecisionStoreTests: XCTestCase {

    private let root = URL(fileURLWithPath: "/tmp/inbox")
    private var store: FolderDecisionStore!

    override func setUp() {
        store = FolderDecisionStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("decisions-\(UUID().uuidString).jsonl"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: store.fileURL) }

    private func decision(_ path: String, _ choice: FolderChoice?, root other: URL? = nil) -> FolderDecision {
        FolderDecision(root: FolderDecisionStore.key(for: other ?? root), path: path, choice: choice)
    }

    func testLatestChoiceForThisRootWins() throws {
        try store.record([decision("A", .keepTogether), decision("B", .leaveInPlace)])
        try store.record([decision("A", .sortIndividually), decision("B", nil),
                          decision("A", .leaveInPlace, root: URL(fileURLWithPath: "/tmp/other"))])
        let saved = store.decisions(for: root)
        XCTAssertEqual(saved["A"]?.choice, .sortIndividually)
        XCTAssertNil(saved["B"], "a cleared choice is gone")
    }

    func testBadLinesAreSkipped() throws {
        try "not json\n".write(to: store.fileURL, atomically: true, encoding: .utf8)
        try store.record([decision("A", .leaveInPlace)])
        XCTAssertEqual(store.decisions(for: root)["A"]?.choice, .leaveInPlace)
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `cannot find type 'FolderDecisionStore' in scope`

- [ ] **Step 3: Implement**

Create `FileOrganizerApp/Models/Services/Folders/FolderDecisionStore.swift`:

```swift
import Foundation

enum FolderChoice: String, Codable, CaseIterable {
    case keepTogether, sortIndividually, leaveInPlace

    var title: String {
        switch self {
        case .keepTogether: return "Keep together"
        case .sortIndividually: return "Sort individually"
        case .leaveInPlace: return "Leave in place"
        }
    }
}

/// What the user decided about one folder in the dry run.
struct FolderDecision: Codable, Equatable {
    /// The organized folder, and the folder's path within it. Together they identify the folder.
    let root: String
    let path: String
    /// Nil when the user has only separated the folder from its numbered set, or the choice was cleared.
    var choice: FolderChoice?
    /// True when this folder must not be grouped with its numbered siblings.
    var separate = false
    var category: String?
    var subfolder: String?
    /// What the theme test had said, for measuring how good it is.
    var testedAs: ThemeResult.Verdict?
    var recordedAt = Date()
}

/// Append-only JSON Lines file of folder decisions, kept in Application Support on this Mac.
final class FolderDecisionStore {

    static let shared = FolderDecisionStore(
        fileURL: LabelStore.defaultURL.deletingLastPathComponent().appendingPathComponent("folder-decisions.jsonl"))

    let fileURL: URL

    init(fileURL: URL) { self.fileURL = fileURL }

    static func key(for root: URL) -> String { root.standardizedFileURL.resolvingSymlinksInPath().path }

    func record(_ decisions: [FolderDecision]) throws {
        guard !decisions.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        for decision in decisions {
            data.append(try encoder.encode(decision))
            data.append(0x0A)
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try data.write(to: fileURL, options: .atomic)
            return
        }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// The latest decision for each folder under `root`, by path. Unreadable lines are skipped.
    func decisions(for root: URL) -> [String: FolderDecision] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let key = Self.key(for: root)
        var latest: [String: FolderDecision] = [:]
        for line in data.split(separator: 0x0A) {
            if let decision = try? decoder.decode(FolderDecision.self, from: Data(line)), decision.root == key {
                latest[decision.path] = decision
            }
        }
        return latest.filter { $0.value.choice != nil || $0.value.separate }
    }

    /// Forget folders that are gone, so a new folder with the same name is tested afresh.
    func forgetMissingFolders(in root: URL) throws {
        let gone = decisions(for: root).values.filter {
            !FileManager.default.fileExists(atPath: root.appendingPathComponent($0.path).path)
        }
        try record(gone.map { FolderDecision(root: $0.root, path: $0.path) })
    }
}
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter FolderDecisionStoreTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/Folders/FolderDecisionStore.swift Tests/FolderDecisionStoreTests.swift
git commit -m "Remember what the user chose for a folder"
```

---

### Task 5: Folder planner

Tests folders from the deepest up, then picks the highest ones that stay whole. It never touches the disk, so the tests use made-up trees.

**Files:**
- Create: `FileOrganizerApp/Models/Services/Folders/FolderPlanner.swift`
- Test: `Tests/FolderPlannerTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/FolderPlannerTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

/// Decisions about made-up folder trees. Nothing here touches the disk.
final class FolderPlannerTests: XCTestCase {

    /// Answers by folder name; everything else has one theme.
    private struct StubJudge: ThemeJudge {
        var answers: [String: ThemeResult.Verdict] = [:]
        func judge(_ question: ThemeQuestion) async -> ThemeResult {
            ThemeResult(verdict: answers[question.folderName] ?? .oneTheme, themes: [question.folderName], reason: "stub")
        }
    }

    private func folder(_ path: String, _ kind: FolderNode.Kind = .ordinary, files: [String] = [], _ folders: [FolderNode] = []) -> FolderNode {
        let url = path.isEmpty ? URL(fileURLWithPath: "/root") : URL(fileURLWithPath: "/root/" + path)
        return FolderNode(url: url, path: path, kind: kind, files: files.map(url.appendingPathComponent), folders: folders)
    }

    private func plan(_ folders: [FolderNode], _ answers: [String: ThemeResult.Verdict] = [:],
                      choices: [String: FolderDecision] = [:]) async -> FolderPlan {
        await FolderPlanner(judge: StubJudge(answers: answers), decisions: choices)
            .plan(folder("", .container, folders))
    }

    private func choice(_ path: String, _ choice: FolderChoice?, separate: Bool = false) -> [String: FolderDecision] {
        [path: FolderDecision(root: "/root", path: path, choice: choice, separate: separate)]
    }

    private func names(_ plan: FolderPlan) -> [[String]] { plan.bundles.map { $0.members.map(\.path) } }

    func testOneThemeAtTheTopStopsTheSearch() async {
        let p = await plan([folder("Trip", files: ["a.pdf"], [folder("Trip/Photos", files: ["b.jpg"])])])
        XCTAssertEqual(names(p), [["Trip"]])
        XCTAssertTrue(p.looseFiles.isEmpty)
    }

    func testSplitParentStillMovesItsOneThemeChildWhole() async {
        let p = await plan([folder("Stuff", files: ["cv.docx"], [folder("Stuff/Smith v Jones", files: ["b.pdf"])])],
                           ["Stuff": .differentThemes])
        XCTAssertEqual(names(p), [["Stuff/Smith v Jones"]])
        XCTAssertEqual(p.looseFiles.map(\.lastPathComponent), ["cv.docx"])
        XCTAssertEqual(p.opened.map(\.node.path), ["Stuff"])
    }

    func testSplitChildTravelsWithAOneThemeParent() async {
        let p = await plan([folder("Trip", files: ["a.pdf"], [folder("Trip/Misc", files: ["b", "c"])])],
                           ["Misc": .differentThemes])
        XCTAssertEqual(names(p), [["Trip"]])
        XCTAssertNil(p.bundles[0].hold)
    }

    func testUnsureFolderIsKeptWholeAndHeld() async {
        let p = await plan([folder("Mix", files: ["a", "b"])], ["Mix": .unsure])
        XCTAssertEqual(names(p), [["Mix"]])
        XCTAssertNotNil(p.bundles[0].hold)
    }

    func testProtectedFolderAtAnyDepthHoldsTheParent() async {
        let deep = folder("Work", files: ["a"], [folder("Work/Src", files: ["b"], [folder("Work/Src/app", .protected)])])
        let p = await plan([deep])
        XCTAssertEqual(names(p), [["Work"]])
        XCTAssertTrue(p.bundles[0].hold?.contains("app") ?? false)

        let kept = await plan([deep], choices: choice("Work", .keepTogether))
        XCTAssertNil(kept.bundles[0].hold)
    }

    func testFiledProtectedAndEmptyFoldersAreIgnored() async {
        let p = await plan([folder("repo", .protected), folder("Empty"),
                            folder("Finance", .container, [folder("Finance/Taxes", .container, [folder("Finance/Taxes/2023", .filed)])])])
        XCTAssertTrue(p.bundles.isEmpty && p.opened.isEmpty && p.looseFiles.isEmpty)
    }

    // MARK: - Numbered sets

    func testNumberedSiblingsAndYearsMoveAsOne() async {
        let p = await plan([folder("Taxes 2023", files: ["a"]), folder("Photos", files: ["x"]), folder("Taxes 2024", files: ["b"])])
        XCTAssertEqual(names(p), [["Taxes 2023", "Taxes 2024"], ["Photos"]])
        XCTAssertNil(p.bundles[0].wrapper)
    }

    func testMemberWithDifferentThemesLeavesTheSet() async {
        let p = await plan([folder("Week 1", files: ["a"]), folder("Week 2", files: ["b"]), folder("Week 3", files: ["c", "d"])],
                           ["Week 3": .differentThemes])
        XCTAssertEqual(names(p), [["Week 1", "Week 2"]])
        XCTAssertEqual(p.opened.map(\.node.path), ["Week 3"])
    }

    func testBareNamesKeepTheirParentsNameUnlessItIsAContainer() async {
        let discs = [folder("Abbey Road/Disc 1", files: ["a"]), folder("Abbey Road/Disc 2", files: ["b"])]
        let inside = await plan([folder("Abbey Road", files: ["bill.pdf"], discs)], ["Abbey Road": .differentThemes])
        XCTAssertEqual(inside.bundles[0].wrapper, "Abbey Road")

        let top = await plan([folder("2023", files: ["a"]), folder("2024", files: ["b"])])
        XCTAssertEqual(names(top), [["2023", "2024"]])
        XCTAssertNil(top.bundles[0].wrapper)
    }

    // MARK: - Choices

    func testChoices() async {
        let trip = folder("Trip", files: ["a.pdf"], [folder("Trip/Photos", files: ["b.jpg"])])

        let sorted = await plan([trip], choices: choice("Trip", .sortIndividually))
        XCTAssertEqual(names(sorted), [["Trip/Photos"]])
        XCTAssertEqual(sorted.looseFiles.map(\.lastPathComponent), ["a.pdf"])

        let left = await plan([trip], choices: choice("Trip", .leaveInPlace))
        XCTAssertTrue(left.bundles.isEmpty && left.looseFiles.isEmpty)
        XCTAssertEqual(left.leftInPlace.map(\.node.path), ["Trip"])

        let kept = await plan([trip], ["Trip": .differentThemes], choices: choice("Trip", .keepTogether))
        XCTAssertEqual(names(kept), [["Trip"]])
        XCTAssertNil(kept.bundles[0].hold)

        let childLeft = await plan([trip], choices: choice("Trip/Photos", .leaveInPlace))
        XCTAssertNotNil(childLeft.bundles[0].hold)
    }

    func testSeparatingASetOpensNoMember() async {
        var choices = choice("Projects 2023", nil, separate: true)
        choices.merge(choice("Projects 2024", nil, separate: true)) { $1 }
        let p = await plan([folder("Projects 2023", files: ["a"]), folder("Projects 2024", files: ["b"])], choices: choices)
        XCTAssertEqual(names(p), [["Projects 2023"], ["Projects 2024"]])
        XCTAssertTrue(p.opened.isEmpty)
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `cannot find 'FolderPlanner' in scope`

- [ ] **Step 3: Implement**

Create `FileOrganizerApp/Models/Services/Folders/FolderPlanner.swift`:

```swift
import Foundation

/// A folder, or a numbered set of folders, that moves as one item.
struct FolderBundle {
    /// One folder, or every member of a numbered set.
    let members: [FolderNode]
    let name: String
    let theme: ThemeResult
    /// Why the bundle must wait for the user. Nil when it may move.
    let hold: String?
    /// Folder to create around the members, for names like "Disc 1" that mean nothing alone.
    let wrapper: String?
    let intent: String?
    /// The user's saved decision, when there is one.
    let decision: FolderDecision?

    var isSet: Bool { members.count > 1 }
    var fileCount: Int { members.reduce(0) { $0 + $1.fileCount } }
}

struct FolderPlan {
    var bundles: [FolderBundle] = []
    var looseFiles: [URL] = []
    /// Folders with different themes, whose contents are planned separately.
    var opened: [(node: FolderNode, theme: ThemeResult)] = []
    /// Folders that stay put because the user said so or they cannot be read.
    var leftInPlace: [(node: FolderNode, reason: String)] = []
}

/// Decides which folders stay whole. Works on a tree already read from disk.
struct FolderPlanner {
    let judge: ThemeJudge
    var decisions: [String: FolderDecision] = [:]

    private struct Tested {
        let node: FolderNode
        let theme: ThemeResult
        let items: [ThemeItem]
        let children: [Tested]
        let blocker: String?

        var intent: String? {
            guard let first = items.first?.intent, items.allSatisfy({ $0.intent == first }) else { return nil }
            return first
        }
    }

    func plan(_ root: FolderNode) async -> FolderPlan {
        var plan = FolderPlan()
        await open(root, into: &plan)
        return plan
    }

    // MARK: - Going down: pick what moves

    /// Containers are never tested themselves; the folders directly inside them are.
    private func open(_ container: FolderNode, into plan: inout FolderPlan) async {
        plan.looseFiles += container.files
        var tested: [Tested] = []
        for child in container.folders {
            switch child.kind {
            case .container: await open(child, into: &plan)
            case .protected, .filed: break
            case .unreadable: plan.leftInPlace.append((child, "could not be read"))
            case .ordinary:
                if !child.isEmpty { tested.append(await test(child, parents: container.path.split(separator: "/").map(String.init))) }
            }
        }
        place(tested, parentName: nil, into: &plan)
    }

    private func place(_ folders: [Tested], parentName: String?, into plan: inout FolderPlan) {
        for group in grouped(folders) {
            let first = group[0]
            if group.count == 1 {
                if decisions[first.node.path]?.choice == .leaveInPlace {
                    plan.leftInPlace.append((first.node, "you chose to leave it in place"))
                    continue
                }
                if first.theme.verdict == .differentThemes {
                    plan.opened.append((first.node, first.theme))
                    plan.looseFiles += first.node.files
                    for child in first.node.folders where child.kind == .unreadable {
                        plan.leftInPlace.append((child, "could not be read"))
                    }
                    place(first.children, parentName: first.node.name, into: &plan)
                    continue
                }
            }
            plan.bundles.append(bundle(group, parentName: parentName))
        }
    }

    private func bundle(_ group: [Tested], parentName: String?) -> FolderBundle {
        let first = group[0]
        let saved = group.compactMap { decisions[$0.node.path] }.filter { $0.choice == .keepTogether }
        let decision = saved.count == group.count ? saved[0] : nil
        let number = NumberedName(first.node.name)
        let unsure = group.first { $0.theme.verdict == .unsure }
        let hold = decision != nil ? nil
            : group.compactMap(\.blocker).first ?? unsure.map { "Kept together: \($0.theme.reason)" }
        let parts = group.map(\.node.name).joined(separator: ", ")
        return FolderBundle(
            members: group.map(\.node),
            name: group.count > 1 ? parts : first.node.name,
            theme: group.count > 1 && unsure == nil
                ? ThemeResult(verdict: .oneTheme, themes: first.theme.themes, reason: "numbered set: \(parts)")
                : (unsure ?? first).theme,
            hold: hold,
            wrapper: number?.isBare == true ? parentName : nil,
            intent: group.allSatisfy { $0.intent == first.intent } ? first.intent : nil,
            decision: decision
        )
    }

    /// Numbered siblings together, everything else alone, in the original order.
    private func grouped(_ folders: [Tested]) -> [[Tested]] {
        var order: [String] = []
        var groups: [String: [Tested]] = [:]
        for folder in folders {
            let path = folder.node.path
            var key = "/" + path   // never equals a stem key
            if folder.theme.verdict != .differentThemes, decisions[path]?.separate != true,
               decisions[path]?.choice != .leaveInPlace, folder.blocker == nil,
               let number = NumberedName(folder.node.name) {
                key = "set:" + number.stem
            }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(folder)
        }
        return order.compactMap { groups[$0] }
    }

    // MARK: - Going up: test each folder

    private func test(_ node: FolderNode, parents: [String]) async -> Tested {
        var children: [Tested] = []
        var items = node.files.map { url in
            ThemeItem(name: url.lastPathComponent,
                      intent: FileMetadata.detectIntent(in: url.lastPathComponent, treatAsFilename: true))
        }
        items += node.otherNames.map { ThemeItem(name: $0) }
        var blocker: String?

        for child in node.folders {
            guard child.canBeTested else {
                items.append(ThemeItem(name: child.name, isFolder: true))
                blocker = blocker ?? (child.kind == .protected ? "Contains the code project \"\(child.name)\""
                                      : "Contains \"\(child.name)\", which could not be read")
                continue
            }
            if child.isEmpty { continue }
            let tested = await test(child, parents: parents + [node.name])
            children.append(tested)
            blocker = blocker ?? tested.blocker
            if decisions[child.path]?.choice == .leaveInPlace {
                blocker = blocker ?? "Contains \"\(child.name)\", which you chose to leave in place"
            }
        }
        for group in grouped(children) {
            // A mixed subfolder does not decide for its parent; its contents are weighed there.
            if group.count == 1, group[0].theme.verdict == .differentThemes {
                items += group[0].items
            } else {
                items.append(ThemeItem(name: group[0].node.name, isFolder: true, intent: group[0].intent))
            }
        }

        let theme: ThemeResult
        switch decisions[node.path]?.choice {
        case .keepTogether: theme = ThemeResult(verdict: .oneTheme, themes: [node.name], reason: "you chose to keep it together")
        case .sortIndividually: theme = ThemeResult(verdict: .differentThemes, reason: "you chose to sort it")
        default:
            if node.files.isEmpty, node.otherNames.isEmpty, node.folders.count == 1, let only = children.first {
                theme = only.theme
            } else {
                theme = await judge.judge(ThemeQuestion(folderName: node.name, parentNames: parents, items: items))
            }
        }
        return Tested(node: node, theme: theme, items: items, children: children, blocker: blocker)
    }
}
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter FolderPlannerTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/Folders/FolderPlanner.swift Tests/FolderPlannerTests.swift
git commit -m "Plan which folders stay whole"
```

---

### Task 6: Where a whole folder goes

Describes a folder to the existing classifier, and takes the person and region from the folder name, or from its files when at least 80% agree.

**Files:**
- Modify: `FileOrganizerApp/Models/Core/FileMetadata.swift`
- Modify: `FileOrganizerApp/Models/Services/Classification/OrganizePlanner.swift`
- Test: `Tests/FolderDestinationTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/FolderDestinationTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

final class FolderDestinationTests: XCTestCase {

    func testPersonComesFromFileNamesOnlyWhenMostAgree() {
        let jon = KnownPerson(displayName: "Jon Paul", matchTokens: ["jon_paul"])
        let result = ClassificationResult(category: "Finance", subfolder: "Taxes", confidence: 0.9)
        func owner(_ files: [String]) -> DocumentOwnership {
            OrganizePlanner.planFolder(metadata: .folder(named: "Zorblat", preview: "about jon_paul"), looseFileNames: files,
                                       classification: result, profile: UserProfile(), knownPeople: [jon]).subject.ownership
        }
        XCTAssertEqual(owner(["jon_paul a", "jon_paul b"]), .other)
        XCTAssertEqual(owner(["jon_paul a", "b", "c"]), .unknown)
    }

    func testFolderNameSaysMoreThanItsFiles() {
        XCTAssertEqual(FileMetadata.folder(named: "Taxes 2023", preview: nil, intent: "payroll").detectedIntent, "tax")
        XCTAssertEqual(FileMetadata.folder(named: "Zorblat", preview: nil, intent: "payroll").detectedIntent, "payroll")
    }
}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `type 'OrganizePlanner' has no member 'planFolder'`

- [ ] **Step 3: Implement**

Modify `FileOrganizerApp/Models/Core/FileMetadata.swift`:

```diff
--- a/FileOrganizerApp/Models/Core/FileMetadata.swift
+++ b/FileOrganizerApp/Models/Core/FileMetadata.swift
@@ -168,6 +168,20 @@ struct FileMetadata: Codable {
         )
     }
     
+    /// Describes a folder to the classifier, which otherwise sees single files.
+    /// `intent` is what its files point to; it counts only when the folder's own name says nothing.
+    static func folder(named name: String, preview: String?, intent: String? = nil) -> FileMetadata {
+        FileMetadata(
+            fileName: name, fileExtension: "", fileNameWithoutExtension: name, fullPath: nil, parentFolder: nil,
+            fileSize: 0, fileSizeFormatted: "", creationDate: nil, modificationDate: nil,
+            fileType: "public.folder", mimeType: nil,
+            isDirectory: true, isHidden: false, isPackage: false,
+            contentPreview: preview, hasTextContent: preview != nil, siblingFiles: nil, folderDepth: 0,
+            commonPatterns: [], isProjectDirectory: false, hasTemporalName: false,
+            detectedIntent: detectIntent(in: name) ?? intent, author: nil, keywords: nil, whereFrom: nil
+        )
+    }
+
     /// Extract document metadata (author, keywords, where from) using Spotlight
     private static func extractDocumentMetadata(from url: URL) -> (author: String?, keywords: [String]?, whereFrom: String?) {
         var author: String? = nil
```

Modify `FileOrganizerApp/Models/Services/Classification/OrganizePlanner.swift`:

```diff
--- a/FileOrganizerApp/Models/Services/Classification/OrganizePlanner.swift
+++ b/FileOrganizerApp/Models/Services/Classification/OrganizePlanner.swift
@@ -18,6 +18,40 @@ enum OrganizePlanner {
         )
     }
 
+    /// Destination for a whole folder. Person and region come from the folder name; when it has
+    /// neither, from the one that at least 80% of the loose files' names point to.
+    static func planFolder(
+        metadata: FileMetadata,
+        looseFileNames: [String],
+        classification: ClassificationResult,
+        profile: UserProfile,
+        knownPeople: [KnownPerson] = []
+    ) -> OrganizeDestination {
+        let subjects = SubjectResolver(profile: profile, knownPeople: knownPeople)
+        let locations = LocationResolver(profile: profile, knownPeople: knownPeople)
+        let nameOnly = FileMetadata.folder(named: metadata.fileName, preview: nil)
+        let fileMetadata = looseFileNames.map { FileMetadata.folder(named: $0, preview: nil) }
+
+        func shared<T>(_ all: [T], _ key: (T) -> String?) -> T? {
+            let groups = Dictionary(grouping: all.filter { key($0) != nil }, by: { key($0)! })
+            guard let biggest = groups.values.max(by: { $0.count < $1.count }),
+                  Double(biggest.count) >= Double(all.count) * 0.8 else { return nil }
+            return biggest[0]
+        }
+
+        var subject = subjects.resolve(nameOnly)
+        if subject.ownership == .unknown, subject.suggestedName == nil,
+           let fromFiles = shared(fileMetadata.map(subjects.resolve), { $0.ownership == .other ? $0.subjectSlug : $0.suggestedName }) {
+            subject = fromFiles
+        }
+        var location = locations.resolve(nameOnly, subject: subject)
+        if location.detectedRegionSlug == nil,
+           let fromFiles = shared(fileMetadata.map { locations.resolve($0, subject: subject) }, \.detectedRegionSlug) {
+            location = fromFiles
+        }
+        return OrganizeDestination(classification: classification, subject: subject, location: location)
+    }
+
     static func targetFolderURL(
         base: URL,
         destination: OrganizeDestination,
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter FolderDestinationTests`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Core/FileMetadata.swift FileOrganizerApp/Models/Services/Classification/OrganizePlanner.swift Tests/FolderDestinationTests.swift
git commit -m "Work out where a whole folder goes"
```

---

### Task 7: Move whole folders in the AI organizer

Joins the parts: plan, dry run, apply and undo. Existing tests that put a file in a subfolder to test per-file behavior now pass `OpenAllJudge`, which opens every folder, so they still test what they were written for.

**Files:**
- Modify: `FileOrganizerApp/Models/Services/AIClassifierMover.swift`
- Modify: `FileOrganizerApp/Models/Services/DryRun.swift`
- Modify: `FileOrganizerApp/Views/DryRunListView.swift`
- Test: `Tests/CorrectionAndLabelTests.swift`
- Test: `Tests/DryRunTests.swift`
- Test: `Tests/FolderMoveTests.swift`
- Test: `Tests/MoveReviewAndUndoTests.swift`
- Test: `Tests/OrganizerSafetyTests.swift`
- Test: `Tests/ReviewAndLearningTests.swift`
- Test: `Tests/SubfolderHandlingTests.swift`
- Test: `Tests/TestUtilities.swift`

- [ ] **Step 1: Write the failing tests**

Modify `Tests/CorrectionAndLabelTests.swift`:

```diff
--- a/Tests/CorrectionAndLabelTests.swift
+++ b/Tests/CorrectionAndLabelTests.swift
@@ -18,7 +18,7 @@ final class CorrectionAndLabelTests: XCTestCase {
         labelsFile = root.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).jsonl")
         let manager = FileClassificationManager(llmService: FailingLLMService())
         manager.enableTelemetry = false
-        mover = AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
     }
 
     override func tearDownWithError() throws {
```

Modify `Tests/DryRunTests.swift`:

```diff
--- a/Tests/DryRunTests.swift
+++ b/Tests/DryRunTests.swift
@@ -47,11 +47,11 @@ final class DryRunTests: XCTestCase {
         try file("old/IMG_20220101_120000.jpg", "dup")
         let before = snapshot()
 
-        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
         let report = try await mover.planWithDryRun().report
 
         XCTAssertEqual(snapshot(), before, "a dry run must not change anything on disk")
-        XCTAssertEqual(report.rows.count, 4, "every file gets a row")
+        XCTAssertEqual(report.rows.filter { $0.kind == .file }.count, 4, "every file gets a row")
 
         let moving = try XCTUnwrap(row(report, "IMG_20240101_120000.jpg", in: "inbox"))
         XCTAssertEqual(moving.proposedLocation, "Media/Photos")
@@ -64,7 +64,7 @@ final class DryRunTests: XCTestCase {
 
     func testTopLevelFileShowsTopLevelAsCurrentLocation() async throws {
         try file("IMG_20240101_120000.jpg")
-        let report = try await AIClassifierMover(sourceFolder: root, classificationManager: manager).planWithDryRun().report
+        let report = try await AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge()).planWithDryRun().report
         let r = try XCTUnwrap(report.rows.first)
         XCTAssertEqual(r.currentLocation, "")
         XCTAssertTrue(report.csv().contains("IMG_20240101_120000.jpg,(top level),Media/Photos,"))
@@ -75,10 +75,10 @@ final class DryRunTests: XCTestCase {
         try file("b/IMG_20240101_120000.jpg", "same")       // identical → skip
         try file("c/IMG_20240101_120000.jpg", "different")  // same name, new content → renamed
 
-        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
         let (plan, report) = try await mover.planWithDryRun()
 
-        XCTAssertEqual(report.rows.map(\.action).sorted { $0.rawValue < $1.rawValue },
+        XCTAssertEqual(report.rows.filter { $0.kind == .file }.map(\.action).sorted { $0.rawValue < $1.rawValue },
                        [.move, .moveRenamed, .alreadyThere].sorted { $0.rawValue < $1.rawValue })
 
         // A real run should put every moved file exactly where the dry run said.
```

Create `Tests/FolderMoveTests.swift`:

```swift
import XCTest
@testable import FileOrganizerApp

/// Whole folders on a real disk: plan, dry run, apply, undo and remembered choices.
final class FolderMoveTests: XCTestCase {

    private let fm = FileManager.default
    private var base: URL!
    private var root: URL!
    private var store: FolderDecisionStore!
    private var stub: StubLLMService!

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.appendingPathComponent("FolderMoveTests-\(UUID().uuidString)")
        root = base.appendingPathComponent("Inbox")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        store = FolderDecisionStore(fileURL: base.appendingPathComponent("folder-decisions.jsonl"))
        stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category": "Projects", "subfolder": "Assets", "confidence": 0.95, "reasoning": "stub"}"#
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: base) }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try path.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func mover() -> AIClassifierMover {
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager, folderDecisions: store)
    }

    private func tree() throws -> [String] {
        try XCTUnwrap(FileScanning.contentPaths(of: root)).filter { !$0.hasPrefix(".fileorganizer") }
    }

    private func exists(_ path: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(path).path) }

    // MARK: - Moving

    func testFolderMovesWholeStaysFiledAndUndoRestoresIt() async throws {
        try make("Zorblat/zorblat one.pdf", "Zorblat/zorblat two.jpg", "Zorblat/.hidden")
        let before = try tree()
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.rows.map(\.title), ["Zorblat (2 files)"])
        XCTAssertEqual(report.rows[0].proposedLocation, "Projects/Assets")
        XCTAssertEqual(report.moveSummary, "1 folder (2 files)")

        let (results, log) = try m.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 1)
        XCTAssertTrue(exists("Projects/Assets/Zorblat/.hidden"))
        XCTAssertFalse(exists("Zorblat"))

        let second = try await mover().planWithDryRun()
        XCTAssertTrue(second.plan.isEmpty, "a filed folder is not reopened")

        _ = try AIClassifierMover.undo(logAt: XCTUnwrap(log))
        XCTAssertEqual(try tree(), before)
    }

    func testInterruptedFolderMoveCanBeUndone() throws {
        try make("Projects/Assets/Zorblat/a.pdf")
        let log = MoveLog(createdAt: Date(), sourceFolder: root.path, entries: [])
        let url = log.url(in: root, inProgress: true)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try log.save(to: url)
        let entry = MoveLog.Entry(from: root.appendingPathComponent("Zorblat").path,
                                  to: root.appendingPathComponent("Projects/Assets/Zorblat").path)
        var data = try Data(contentsOf: url)
        data.append(0x0A)
        data.append(try JSONEncoder().encode(entry))
        try data.write(to: url)

        XCTAssertEqual(try AIClassifierMover.undo(logAt: url).restored, 1)
        XCTAssertTrue(exists("Zorblat/a.pdf"))
    }

    func testFolderChangedAfterTheDryRunIsSkipped() async throws {
        try make("Zorblat/zorblat one.pdf", "Zorblat/zorblat deep/two.pdf")
        let m = mover()
        let plan = try await m.planWithDryRun().plan
        try make("Zorblat/zorblat deep/new.txt")
        let (results, log) = try m.applyMoves(plan)
        XCTAssertEqual(results.skippedFiles, 1)
        XCTAssertNil(log)
        XCTAssertTrue(exists("Zorblat/zorblat deep/new.txt"))
    }

    // MARK: - Name clashes

    func testDifferentFolderWithTheSameNameIsNeverMerged() async throws {
        try make("App v1.2/one.txt", "Projects/Assets/App v1.2/two.txt")
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.rows[0].action, .moveRenamed)
        XCTAssertTrue(report.rows[0].proposedName.hasPrefix("App v1.2_"))
        _ = try m.applyMoves(plan)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Projects/Assets/App v1.2").path), ["two.txt"])
    }

    func testIdenticalFolderIsLeftInPlace() async throws {
        try make("Zorblat/a.txt")
        try fm.createDirectory(at: root.appendingPathComponent("Projects/Assets"), withIntermediateDirectories: true)
        try fm.copyItem(at: root.appendingPathComponent("Zorblat"), to: root.appendingPathComponent("Projects/Assets/Zorblat"))
        let (_, report) = try await mover().planWithDryRun()
        XCTAssertEqual(report.rows[0].action, .alreadyThere)
    }

    func testFileWithTheFoldersNameIsNotOverwritten() async throws {
        try make("Zorblat/a.txt", "Projects/Assets/Zorblat")
        let m = mover()
        _ = try m.applyMoves(try await m.planWithDryRun().plan.filter { $0.folder != nil })
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Projects/Assets/Zorblat")), "Projects/Assets/Zorblat")
    }

    func testSetIsHeldWhenOneOfItsNamesIsTaken() async throws {
        try make("Zorblat 2023/a.txt", "Zorblat 2024/b.txt", "Projects/Assets/Zorblat 2023/other.txt")
        let (plan, report) = try await mover().planWithDryRun()
        XCTAssertEqual(report.rows.map(\.kind), [.set])
        XCTAssertEqual(report.rows[0].action, .needsReview)
        XCTAssertTrue(plan.isEmpty)
    }

    func testSetMovesSideBySide() async throws {
        try make("Zorblat 2023/a.txt", "Zorblat 2024/b.txt")
        let m = mover()
        let (plan, report) = try await m.planWithDryRun()
        XCTAssertEqual(report.moveSummary, "2 folders (2 files)")
        let (results, _) = try m.applyMoves(plan)
        XCTAssertEqual(results.movedFiles, 2)
        XCTAssertTrue(exists("Projects/Assets/Zorblat 2023/a.txt") && exists("Projects/Assets/Zorblat 2024/b.txt"))
    }

    // MARK: - Whose folder it is

    func testFolderWithANewNameIsHeldUntilAnswered() async throws {
        try make("MORGAN, JAMIE/morgan one.pdf", "MORGAN, JAMIE/morgan two.pdf")
        let m = mover()
        let files = try await m.classifyAll()
        let asked = m.buildPlan(from: files)
        XCTAssertEqual(asked.report.rows[0].action, .needsPerson)
        XCTAssertTrue(asked.plan.isEmpty)

        let jamie = KnownPerson(displayName: "Jamie Morgan", matchTokens: ["jamie morgan"])
        let answered = m.buildPlan(from: m.updatingPeople(in: files, profile: UserProfile(), knownPeople: [jamie]))
        XCTAssertEqual(answered.report.rows[0].proposedLocation, "Others/Jamie Morgan/Projects/Assets")
        XCTAssertEqual(answered.plan.first?.folder?.members.count, 1)
    }

    // MARK: - Choices

    func testUnsureFolderWaitsUntilKeptTogetherAndTheChoiceIsRemembered() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg")
        let m = mover()
        let known = try await m.classifyAll()
        let row = m.buildPlan(from: known).report.rows[0]
        XCTAssertEqual(row.action, .needsReview)
        XCTAssertTrue(m.buildPlan(from: known).plan.isEmpty)

        try m.choose(.keepTogether, for: row, category: "Personal", subfolder: "General")
        let again = m.buildPlan(from: try await m.classifyAll(reusing: known))
        XCTAssertEqual(again.report.rows[0].proposedLocation, "Personal/General")
        XCTAssertEqual(again.plan.count, 1)

        let later = try await mover().planWithDryRun()
        XCTAssertEqual(later.report.rows[0].proposedLocation, "Personal/General")
    }

    func testSortIndividuallyShowsAnOpenedRowAndKeepsOtherAnswers() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg", "loose.pdf")
        let m = mover()
        let known = try await m.classifyAll()
        let row = try XCTUnwrap(m.buildPlan(from: known).report.rows.first { $0.kind == .folder })
        try m.choose(.sortIndividually, for: row)
        var classified: [String] = []
        let files = try await m.classifyAll(reusing: known, progressCallback: { _, _, name, _ in classified.append(name) })
        XCTAssertEqual(Set(classified), ["alpha.pdf", "beta.jpg"], "loose.pdf keeps its earlier answer")
        let report = m.buildPlan(from: files).report
        XCTAssertEqual(report.rows.filter { $0.action == .opened }.map(\.fileName), ["Zorblat"])
        XCTAssertEqual(report.rows.filter { $0.kind == .file }.count, 3)
    }

    func testChoicesAreForgottenOnceTheFolderHasMoved() async throws {
        try make("Zorblat/alpha.pdf", "Zorblat/beta.jpg")
        let m = mover()
        let row = m.buildPlan(from: try await m.classifyAll()).report.rows[0]
        try m.choose(.keepTogether, for: row, category: "Finance", subfolder: "Taxes")
        XCTAssertEqual(store.decisions(for: root).count, 1)
        _ = try m.applyMoves(try await m.planWithDryRun().plan)
        XCTAssertTrue(store.decisions(for: root).isEmpty, "a new folder with this name must be tested afresh")
    }
}
```

Modify `Tests/MoveReviewAndUndoTests.swift`:

```diff
--- a/Tests/MoveReviewAndUndoTests.swift
+++ b/Tests/MoveReviewAndUndoTests.swift
@@ -34,7 +34,7 @@ final class MoveReviewAndUndoTests: XCTestCase {
     }
 
     private func mover() -> AIClassifierMover {
-        AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
     }
 
     // MARK: - Plan
```

Modify `Tests/OrganizerSafetyTests.swift`:

```diff
--- a/Tests/OrganizerSafetyTests.swift
+++ b/Tests/OrganizerSafetyTests.swift
@@ -59,7 +59,7 @@ final class OrganizerSafetyTests: XCTestCase {
     }
 
     private func runAI() async throws -> FileMoveResults {
-        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
         let plan = try await m.planMoves(progressCallback: { _, _, _, _ in }, classificationCallback: { _, _, _ in })
         return try m.applyMoves(plan).results
     }
@@ -124,7 +124,7 @@ final class OrganizerSafetyTests: XCTestCase {
     func testFolderCreatedForAFailedMoveIsRemoved() async throws {
         let locked = root.appendingPathComponent("locked")
         try file("locked/IMG_20240101_120000.jpg")
-        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        let m = AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
         let plan = try await m.planMoves(progressCallback: { _, _, _, _ in }, classificationCallback: { _, _, _ in })
         XCTAssertEqual(plan.count, 1)
 
```

Modify `Tests/ReviewAndLearningTests.swift`:

```diff
--- a/Tests/ReviewAndLearningTests.swift
+++ b/Tests/ReviewAndLearningTests.swift
@@ -32,7 +32,7 @@ final class ReviewAndLearningTests: XCTestCase {
         builder.pastAnswers = past
         let manager = FileClassificationManager(llmService: llm, promptBuilder: builder)
         manager.enableTelemetry = false
-        return AIClassifierMover(sourceFolder: root, classificationManager: manager)
+        return AIClassifierMover(sourceFolder: root, classificationManager: manager, themeJudge: OpenAllJudge())
     }
 
     private func answer(_ category: String, _ subfolder: String, _ confidence: Double) -> StubLLMService {
```

Modify `Tests/SubfolderHandlingTests.swift`:

```diff
--- a/Tests/SubfolderHandlingTests.swift
+++ b/Tests/SubfolderHandlingTests.swift
@@ -105,7 +105,7 @@ final class SubfolderHandlingTests: XCTestCase {
         
         let mover = AIClassifierMover(
             sourceFolder: tempDirectory,
-            classificationManager: classificationManager
+            classificationManager: classificationManager, themeJudge: OpenAllJudge()
         )
         
         var processedFiles: [String] = []
@@ -321,7 +321,7 @@ final class SubfolderHandlingTests: XCTestCase {
             block: { [self] in
                 let mover = AIClassifierMover(
                     sourceFolder: self.tempDirectory,
-                    classificationManager: self.classificationManager
+                    classificationManager: self.classificationManager, themeJudge: OpenAllJudge()
                 )
 
                 var classifications: [(FileMetadata, ClassificationResult, OrganizeDestination)] = []
```

Modify `Tests/TestUtilities.swift`:

```diff
--- a/Tests/TestUtilities.swift
+++ b/Tests/TestUtilities.swift
@@ -74,3 +74,10 @@ extension FileMetadata {
         )
     }
 }
+
+/// Opens every folder, for tests about how single files are handled.
+struct OpenAllJudge: ThemeJudge {
+    func judge(_ question: ThemeQuestion) async -> ThemeResult {
+        ThemeResult(verdict: .differentThemes, themes: ["test"], reason: "test opens every folder")
+    }
+}
```

- [ ] **Step 2: Check that they fail**

Run: `swift build --build-tests`
Expected: the build fails, with errors including `extra argument 'themeJudge' in call`

- [ ] **Step 3: Implement**

Modify `FileOrganizerApp/Models/Services/AIClassifierMover.swift`:

```diff
--- a/FileOrganizerApp/Models/Services/AIClassifierMover.swift
+++ b/FileOrganizerApp/Models/Services/AIClassifierMover.swift
@@ -1,6 +1,28 @@
 import Foundation
 
-/// One file the AI run intends to move. Produced by `planMoves`, consumed by `applyMoves`.
+/// What a planned move carries when it is a whole folder or a numbered set.
+struct FolderMove {
+    /// One folder, or every member of a set.
+    let members: [URL]
+    /// Paths of the members within the organized folder.
+    let paths: [String]
+    let name: String
+    let fileCount: Int
+    /// Names of the files directly inside the members, used to tell whose folder it is.
+    let looseFileNames: [String]
+    /// Folder to create around the members, for names like "Disc 1".
+    let wrapper: String?
+    let theme: ThemeResult
+    /// Why it waits for the user. Nil when it may move.
+    var hold: String?
+    /// What was inside each member when it was planned, to notice later changes.
+    let contents: [[String]]
+
+    var isSet: Bool { members.count > 1 }
+    var isUnchanged: Bool { zip(members, contents).allSatisfy { FileScanning.contentPaths(of: $0) == $1 } }
+}
+
+/// One file or folder the AI run intends to move. Produced by `planMoves`, consumed by `applyMoves`.
 /// Planning never touches the disk, so the user can review the list before anything moves.
 struct PlannedMove: Identifiable {
     let id = UUID()
@@ -16,12 +38,14 @@ struct PlannedMove: Identifiable {
     var predicted: ClassificationResult? = nil
     /// True when the user said the proposed folder is right.
     var confirmed = false
+    /// Set when this moves a whole folder.
+    var folder: FolderMove? = nil
 
-    var fileName: String { source.lastPathComponent }
+    var fileName: String { folder?.name ?? source.lastPathComponent }
     var isCorrected: Bool { predicted != nil }
     /// A guess nobody has checked: listed in the dry run but never moved.
-    var needsReview: Bool { classification.needsReview && !confirmed }
-    /// A person found in the file name who is not in Known People. Asked about separately,
+    var needsReview: Bool { (classification.needsReview || folder?.hold != nil) && !confirmed }
+    /// A person found in the name who is not in Known People. Asked about separately,
     /// because agreeing with the folder says nothing about whose file it is.
     var suggestedName: String? { destination.subject.suggestedName }
 }
@@ -166,12 +190,19 @@ class AIClassifierMover {
     let classificationManager: FileClassificationManager
     private(set) var profile: UserProfile
     private(set) var knownPeople: [KnownPerson]
+    let themeJudge: ThemeJudge
+    /// The user's saved folder choices. Nil keeps no choices.
+    let folderDecisions: FolderDecisionStore?
+    /// Folders the last `classifyAll` opened or left alone, for the dry run.
+    private(set) var folderPlan = FolderPlan()
 
     init(
         sourceFolder: URL,
         classificationManager: FileClassificationManager,
         profile: UserProfile = UserProfile(),
-        knownPeople: [KnownPerson] = []
+        knownPeople: [KnownPerson] = [],
+        themeJudge: ThemeJudge = RuleThemeJudge(),
+        folderDecisions: FolderDecisionStore? = nil
     ) {
         self.sourceFolder = sourceFolder
         self.baseTargetFolder = sourceFolder
@@ -180,6 +211,17 @@ class AIClassifierMover {
         p.syncDerivedFields()
         self.profile = p
         self.knownPeople = knownPeople
+        self.themeJudge = themeJudge
+        self.folderDecisions = folderDecisions
+    }
+
+    private var filingStructure: FilingStructure {
+        let root = profile.othersRootFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
+        return FilingStructure(
+            pairs: ClassificationSchema.validPairs,
+            othersRoot: root.isEmpty ? "Others" : root,
+            regions: Set(RegionCatalog.rules.map(\.slug) + knownPeople.compactMap(\.regionSlug))
+        )
     }
 
     // MARK: - Plan (no disk changes)
@@ -203,24 +245,42 @@ class AIClassifierMover {
         return buildPlan(from: files)
     }
 
-    /// Classify every organizable file. One entry per file, including files already in place.
+    /// Decide which folders stay whole, then classify each folder and each loose file.
+    /// One entry per item, including files already in place. Pass the entries of an earlier
+    /// call as `known` to keep their answers after a folder choice changes.
     func classifyAll(
+        reusing known: [PlannedMove] = [],
         progressCallback: @escaping (Int, Int, String, String?) -> Void = { _, _, _, _ in },
         classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void = { _, _, _ in }
     ) async throws -> [PlannedMove] {
-        // Skips hidden items, .app bundles and code-project folders (moving their files breaks them).
-        let files = FileScanning.organizableFiles(in: sourceFolder)
+        let tree = FolderTree.read(sourceFolder, structure: filingStructure)
+        let planner = FolderPlanner(judge: themeJudge, decisions: folderDecisions?.decisions(for: sourceFolder) ?? [:])
+        let folderPlan = await planner.plan(tree)
+        self.folderPlan = folderPlan
+
+        let knownFiles = Dictionary(known.filter { $0.folder == nil }.map { ($0.source.path, $0) }, uniquingKeysWith: { $1 })
+        let knownFolders = Dictionary(known.compactMap { item in item.folder.map { ($0.paths, item) } }, uniquingKeysWith: { $1 })
+        var all: [PlannedMove] = folderPlan.looseFiles.compactMap { knownFiles[$0.path] }
 
         var fileMetadata: [(URL, FileMetadata)] = []
-        for file in files {
+        for file in folderPlan.looseFiles where knownFiles[file.path] == nil {
+            try Task.checkCancellation()
             if let metadata = FileMetadata.extract(from: file, includePreview: true, maxPreviewLength: 500) {
                 fileMetadata.append((file, metadata))
             }
         }
 
-        let totalFiles = fileMetadata.count
+        let totalFiles = fileMetadata.count + folderPlan.bundles.count
         var processed = 0
-        var all: [PlannedMove] = []
+
+        for bundle in folderPlan.bundles {
+            try Task.checkCancellation()
+            let item = await entry(for: bundle, known: knownFolders[bundle.members.map(\.path)])
+            all.append(item)
+            processed += 1
+            progressCallback(processed, totalFiles, item.fileName, item.relativePath)
+            classificationCallback(item.metadata, item.classification, item.destination)
+        }
 
         let batchSize = 10
         for batchStart in stride(from: 0, to: fileMetadata.count, by: batchSize) {
@@ -255,11 +315,18 @@ class AIClassifierMover {
 
         for item in files {
             var next = planner
-            var (action, landing) = next.decide(source: item.source, targetFolder: item.targetFolder)
-            if item.suggestedName != nil || (action.movesFile && item.needsReview) {
+            var hold: String?
+            var action: DryRunRow.Action
+            var landing: URL
+            if let folder = item.folder {
+                (action, landing, hold) = next.decide(folder: folder, targetFolder: item.targetFolder, confirmed: item.confirmed)
+            } else {
+                (action, landing) = next.decide(source: item.source, targetFolder: item.targetFolder)
+            }
+            if item.suggestedName != nil || (action.movesFile && (item.needsReview || hold != nil)) {
                 // Not moving, so it must not reserve a name in the target folder.
                 action = item.suggestedName != nil ? .needsPerson : .needsReview
-                landing = item.targetFolder.appendingPathComponent(item.fileName)
+                landing = item.targetFolder.appendingPathComponent(item.source.lastPathComponent)
             } else {
                 planner = next
             }
@@ -268,15 +335,19 @@ class AIClassifierMover {
                 fileName: item.fileName,
                 currentLocation: planner.relativeFolder(of: item.source.deletingLastPathComponent()),
                 proposedLocation: planner.relativeFolder(of: landing.deletingLastPathComponent()),
-                proposedName: landing.lastPathComponent,
+                proposedName: item.folder?.isSet == true ? item.fileName : landing.lastPathComponent,
                 action: action,
                 category: c.category,
                 subfolder: c.subfolder,
                 confidence: c.confidence,
                 method: c.method.rawValue,
-                reason: c.reasoning,
+                reason: item.folder.map { [hold ?? $0.hold ?? $0.theme.reason, c.reasoning].compactMap { $0 }.joined(separator: "; ") }
+                    ?? c.reasoning,
                 sourcePath: item.source.path,
                 corrected: item.isCorrected,
+                kind: item.folder.map { $0.isSet ? .set : .folder } ?? .file,
+                fileCount: item.folder?.fileCount ?? 1,
+                folderPaths: item.folder?.paths ?? [],
                 suggestedName: item.suggestedName
             ))
             if action == .noChange || action.isHeld { continue }
@@ -284,6 +355,17 @@ class AIClassifierMover {
             move.existingCopy = action == .alreadyThere ? landing : nil
             plan.append(move)
         }
+        for (nodes, action) in [(folderPlan.opened.map { ($0.node, $0.theme.reason) }, DryRunRow.Action.opened),
+                                (folderPlan.leftInPlace.map { ($0.node, $0.reason) }, .leftInPlace)] {
+            for (node, reason) in nodes {
+                let parent = planner.relativeFolder(of: node.url.deletingLastPathComponent())
+                report.rows.append(DryRunRow(
+                    fileName: node.name, currentLocation: parent, proposedLocation: parent, proposedName: node.name,
+                    action: action, reason: reason, sourcePath: node.url.path,
+                    kind: .folder, fileCount: node.fileCount, folderPaths: [node.path]
+                ))
+            }
+        }
         return (plan, report)
     }
 
@@ -314,6 +396,74 @@ class AIClassifierMover {
         return updated
     }
 
+    /// A whole folder is classified once, from its name and a list of what is in it.
+    private func entry(for bundle: FolderBundle, known: PlannedMove?) async -> PlannedMove {
+        let title = bundle.wrapper ?? bundle.members[0].name
+        let inside = bundle.members.flatMap { $0.files.map(\.lastPathComponent) + $0.otherNames + $0.folders.map(\.name) }
+        let preview = "Folder about \(bundle.theme.themes.joined(separator: ", ")). Contains: \(inside.joined(separator: ", "))"
+        let metadata = FileMetadata.folder(named: title, preview: String(preview.prefix(500)), intent: bundle.intent)
+
+        let classification: ClassificationResult
+        if let category = bundle.decision?.category, let subfolder = bundle.decision?.subfolder,
+           ClassificationSchema.allows(category: category, subfolder: subfolder) {
+            classification = ClassificationResult(category: category, subfolder: subfolder, confidence: 1.0,
+                                                  reasoning: "you chose this folder", method: .user)
+        } else if let known, known.classification.method != .user {
+            classification = known.classification
+        } else {
+            classification = await classificationManager.classifyFile(metadata)
+        }
+
+        let looseNames = bundle.members.flatMap { $0.files.map(\.lastPathComponent) }
+        let members = bundle.members.map(\.url)
+        let contents = members.map { FileScanning.contentPaths(of: $0) }
+        return folderEntry(
+            FolderMove(members: members, paths: bundle.members.map(\.path), name: bundle.name,
+                       fileCount: bundle.fileCount, looseFileNames: looseNames, wrapper: bundle.wrapper, theme: bundle.theme,
+                       hold: contents.contains { $0 == nil } ? "Part of it could not be read" : bundle.hold,
+                       contents: contents.map { $0 ?? [] }),
+            metadata: metadata, classification: classification, confirmed: bundle.decision?.category != nil
+        )
+    }
+
+    private func folderEntry(_ folder: FolderMove, metadata: FileMetadata, classification: ClassificationResult,
+                             confirmed: Bool) -> PlannedMove {
+        let destination = OrganizePlanner.planFolder(
+            metadata: metadata, looseFileNames: folder.looseFileNames, classification: classification,
+            profile: profile, knownPeople: knownPeople
+        )
+        var target = OrganizePlanner.targetFolderURL(base: baseTargetFolder, destination: destination, profile: profile)
+        var relativePath = destination.relativePath(profile: profile)
+        if let wrapper = folder.wrapper {
+            target.appendPathComponent(wrapper)
+            relativePath += "/" + wrapper
+        }
+        return PlannedMove(
+            source: folder.members[0], metadata: metadata, classification: classification, destination: destination,
+            targetFolder: target, relativePath: relativePath, confirmed: confirmed, folder: folder
+        )
+    }
+
+    /// Save the user's choice for a folder row. Call `classifyAll(reusing:)` afterwards.
+    /// Keeping a folder together also accepts `category`/`subfolder` as its place.
+    func choose(_ choice: FolderChoice, for row: DryRunRow, category: String? = nil, subfolder: String? = nil) throws {
+        guard let folderDecisions else { return }
+        let saved = folderDecisions.decisions(for: sourceFolder)
+        let separating = row.kind == .set && choice == .sortIndividually
+        let theme = folderPlan.opened.first { [$0.node.path] == row.folderPaths }?.theme
+            ?? folderPlan.bundles.first { $0.members.map(\.path) == row.folderPaths }?.theme
+        try folderDecisions.record(row.folderPaths.map { path in
+            FolderDecision(
+                root: FolderDecisionStore.key(for: sourceFolder), path: path,
+                choice: separating ? nil : choice,
+                separate: separating || saved[path]?.separate == true,
+                category: choice == .keepTogether ? category : nil,
+                subfolder: choice == .keepTogether ? subfolder : nil,
+                testedAs: theme?.verdict
+            )
+        })
+    }
+
     /// Work out every destination again after the profile or Known People changed.
     /// Folders, corrections and confirmations are kept; nothing is classified again.
     func updatingPeople(
@@ -323,6 +473,9 @@ class AIClassifierMover {
         profile.syncDerivedFields()
         knownPeople = newPeople
         return files.map { item in
+            if let folder = item.folder {
+                return folderEntry(folder, metadata: item.metadata, classification: item.classification, confirmed: item.confirmed)
+            }
             var updated = entry(source: item.source, metadata: item.metadata, classification: item.classification)
             updated.predicted = item.predicted
             updated.confirmed = item.confirmed
@@ -367,40 +520,46 @@ class AIClassifierMover {
 
         for (i, item) in plan.enumerated() {
             progressCallback(i + 1, plan.count, item.fileName)
-            guard fm.fileExists(atPath: item.source.path) else {
+            let sources = item.folder?.members ?? [item.source]
+            // A folder that changed since the dry run is not the one the user reviewed.
+            guard sources.allSatisfy({ fm.fileExists(atPath: $0.path) }), item.folder?.isUnchanged ?? true else {
                 skipped += 1
                 continue
             }
-            // Re-checked here: an earlier file in this same run may have just put identical content there.
-            let target: URL
-            switch FileScanning.placement(of: item.source, in: item.targetFolder) {
-            case .identicalExists:
-                duplicates += 1
-                continue
-            case .moveTo(let url):
-                target = url
-            }
-            let record = MoveLog.Entry(from: item.source.path, to: target.path)
-            let activeJournal = try journal ?? MoveJournal(for: log, in: sourceFolder)
-            journal = activeJournal
-            do {
-                try activeJournal.willMove(record)
-                // Create the folder only now, for a file that is about to arrive.
-                try fm.createDirectory(at: item.targetFolder, withIntermediateDirectories: true)
-                try fm.moveItem(at: item.source, to: target)
-                log.entries.append(record)
-                moved += 1
-                // Don't leave behind source folders this move emptied.
-                FileScanning.removeEmptyFolders(from: item.source.deletingLastPathComponent(), upTo: sourceFolder)
-            } catch {
-                errors += 1
-                // Don't leave behind a folder made for a file that never arrived.
-                FileScanning.removeEmptyFolders(from: item.targetFolder, upTo: sourceFolder)
-                print("Error moving file \(item.fileName): \(error.localizedDescription)")
+            for source in sources {
+                // Re-checked here: an earlier file in this same run may have just put identical content there.
+                let target: URL
+                switch item.folder == nil ? FileScanning.placement(of: source, in: item.targetFolder)
+                                          : FileScanning.folderPlacement(of: source, in: item.targetFolder) {
+                case .identicalExists:
+                    duplicates += 1
+                    continue
+                case .moveTo(let url):
+                    target = url
+                }
+                let record = MoveLog.Entry(from: source.path, to: target.path)
+                let activeJournal = try journal ?? MoveJournal(for: log, in: sourceFolder)
+                journal = activeJournal
+                do {
+                    try activeJournal.willMove(record)
+                    // Create the folder only now, for a file that is about to arrive.
+                    try fm.createDirectory(at: item.targetFolder, withIntermediateDirectories: true)
+                    try fm.moveItem(at: source, to: target)
+                    log.entries.append(record)
+                    moved += 1
+                    // Don't leave behind source folders this move emptied.
+                    FileScanning.removeEmptyFolders(from: source.deletingLastPathComponent(), upTo: sourceFolder)
+                } catch {
+                    errors += 1
+                    // Don't leave behind a folder made for a file that never arrived.
+                    FileScanning.removeEmptyFolders(from: item.targetFolder, upTo: sourceFolder)
+                    print("Error moving file \(item.fileName): \(error.localizedDescription)")
+                }
             }
         }
 
         let logURL = journal?.finish(with: log, in: sourceFolder)
+        try? folderDecisions?.forgetMissingFolders(in: sourceFolder)
 
         let results = FileMoveResults(
             processedFiles: plan.count,
```

Modify `FileOrganizerApp/Models/Services/DryRun.swift`:

```diff
--- a/FileOrganizerApp/Models/Services/DryRun.swift
+++ b/FileOrganizerApp/Models/Services/DryRun.swift
@@ -6,8 +6,10 @@ struct DryRunRow: Identifiable {
         case move = "Move"
         case moveRenamed = "Move (renamed)"
         case alreadyThere = "Skip: identical copy already there"
-        case needsReview = "Needs review: low confidence"
+        case needsReview = "Needs review"
         case needsPerson = "Needs review: new name"
+        case opened = "Opened: different themes"
+        case leftInPlace = "Left in place"
         case noChange = "No change: already in place"
         case noRule = "No change: no matching rule"
 
@@ -16,6 +18,8 @@ struct DryRunRow: Identifiable {
         var isHeld: Bool { self == .needsReview || self == .needsPerson }
     }
 
+    enum Kind: String { case file = "File", folder = "Folder", set = "Set" }
+
     let id = UUID()
     let fileName: String
     /// Folder the file is in now, relative to the organised folder ("" = top level).
@@ -34,6 +38,15 @@ struct DryRunRow: Identifiable {
     var sourcePath: String? = nil
     /// True when the user changed the classifier's answer for this file.
     var corrected: Bool = false
+    var kind: Kind = .file
+    var fileCount = 1
+    /// Paths within the organized folder of the folder, or of each member of a set.
+    var folderPaths: [String] = []
+
+    /// "Japan Trip 2024 (14 files)" for a folder.
+    var title: String {
+        kind == .file ? fileName : "\(fileName) (\(fileCount) \(fileCount == 1 ? "file" : "files"))"
+    }
     /// Name to ask the user about: is this file about them?
     var suggestedName: String? = nil
 }
@@ -49,7 +62,20 @@ struct DryRunReport {
     /// Files held back until the user answers a question about them.
     var reviewCount: Int { rows.filter { $0.action.isHeld }.count }
 
-    static let csvHeader = "File Name,Current Location,Proposed Location,Proposed Name,Action,Category,Subfolder,Confidence,Method,Reason"
+    /// "3 folders (52 files) and 18 files", counting only what would move.
+    var moveSummary: String {
+        let moving = rows.filter { $0.action.movesFile }
+        let folders = moving.filter { $0.kind != .file }
+        let folderCount = folders.reduce(0) { $0 + max(1, $1.folderPaths.count) }
+        let inside = folders.reduce(0) { $0 + $1.fileCount }
+        let files = moving.count - folders.count
+        func counted(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
+        if folderCount == 0 { return counted(files, "file") }
+        let folderText = "\(counted(folderCount, "folder")) (\(counted(inside, "file")))"
+        return files == 0 ? folderText : "\(folderText) and \(counted(files, "file"))"
+    }
+
+    static let csvHeader = "File Name,Current Location,Proposed Location,Proposed Name,Action,Category,Subfolder,Confidence,Method,Reason,Kind,File Count"
 
     func csv() -> String {
         var out = Self.csvHeader + "\n"
@@ -65,6 +91,8 @@ struct DryRunReport {
                 r.confidence.map { String(format: "%.2f", $0) } ?? "",
                 r.method ?? "",
                 r.reason ?? "",
+                r.kind.rawValue,
+                String(r.fileCount),
             ]
             out += fields.map(Self.csvEscape).joined(separator: ",") + "\n"
         }
@@ -128,6 +156,39 @@ struct DryRunPlanner {
         }
     }
 
+    /// The same for a whole folder or numbered set. `hold` says why it must wait for the user.
+    /// The landing place is that of the first member.
+    mutating func decide(folder: FolderMove, targetFolder: URL, confirmed: Bool)
+        -> (action: DryRunRow.Action, destination: URL, hold: String?) {
+        let first = targetFolder.appendingPathComponent(folder.members[0].lastPathComponent)
+        if folder.members.contains(where: { FileScanning.isInside(targetFolder, $0) }) {
+            return (.needsReview, first, "It would move into itself")
+        }
+        var landings: [URL] = []
+        var copies = 0
+        var renamed = false
+        for member in folder.members {
+            let candidate = targetFolder.appendingPathComponent(member.lastPathComponent)
+            if let earlier = claimed[Self.key(candidate)] {
+                if FileScanning.sameFolderContent(member, earlier) { copies += 1; continue }
+                renamed = true
+                landings.append(FileScanning.timestamped(member, in: targetFolder))
+                continue
+            }
+            switch FileScanning.folderPlacement(of: member, in: targetFolder) {
+            case .identicalExists: copies += 1
+            case .moveTo(let url):
+                if url.lastPathComponent != member.lastPathComponent { renamed = true }
+                landings.append(url)
+            }
+        }
+        if copies == folder.members.count { return (.alreadyThere, first, nil) }
+        for (member, url) in zip(folder.members, landings) { claimed[Self.key(url)] = member }
+        let clash = folder.isSet && (renamed || copies > 0) && !confirmed
+        return (renamed ? .moveRenamed : .move, landings[0],
+                clash ? "A folder of this set already exists at the destination" : nil)
+    }
+
     /// Path of `url`'s folder relative to the organised folder ("" for the top level).
     func relativeFolder(of url: URL) -> String {
         let root = Self.key(sourceFolder)
```

Modify `FileOrganizerApp/Views/DryRunListView.swift`:

```diff
--- a/FileOrganizerApp/Views/DryRunListView.swift
+++ b/FileOrganizerApp/Views/DryRunListView.swift
@@ -191,7 +191,7 @@ struct DryRunListView: View {
         case .move: return .primary
         case .moveRenamed: return .orange
         case .alreadyThere, .needsReview, .needsPerson: return .orange
-        case .noChange, .noRule: return .secondary
+        case .noChange, .noRule, .opened, .leftInPlace: return .secondary
         }
     }
 
```

- [ ] **Step 4: Check that they pass**

Run: `swift test --filter 'FolderMoveTests|DryRunTests|CorrectionAndLabelTests|MoveReviewAndUndoTests|OrganizerSafetyTests|ReviewAndLearningTests|SubfolderHandlingTests|DestinationTests'`
Expected: `0 failures`

- [ ] **Step 5: Commit**

```bash
git add FileOrganizerApp/Models/Services/AIClassifierMover.swift FileOrganizerApp/Models/Services/DryRun.swift FileOrganizerApp/Views/DryRunListView.swift Tests/CorrectionAndLabelTests.swift Tests/DryRunTests.swift Tests/FolderMoveTests.swift Tests/MoveReviewAndUndoTests.swift Tests/OrganizerSafetyTests.swift Tests/ReviewAndLearningTests.swift Tests/SubfolderHandlingTests.swift Tests/TestUtilities.swift
git commit -m "Move whole folders in the AI organizer"
```

---

### Task 8: The three choices in the dry run

Adds the folder menu, and plans again after a choice while keeping the answers already given for other items. SwiftUI views have no unit tests here, so this is checked by the build and by hand in Task 9.

**Files:**
- Modify: `FileOrganizerApp/Views/AIClassificationView.swift`
- Modify: `FileOrganizerApp/Views/DryRunListView.swift`

- [ ] **Step 1: Implement**

Modify `FileOrganizerApp/Views/AIClassificationView.swift`:

```diff
--- a/FileOrganizerApp/Views/AIClassificationView.swift
+++ b/FileOrganizerApp/Views/AIClassificationView.swift
@@ -173,6 +173,7 @@ struct AIClassificationView: View {
                     DryRunListView(report: dryRun,
                                    onCorrect: { row, category, subfolder in correct(row, category, subfolder) },
                                    onConfirm: { row in confirm(row) },
+                                   onChooseFolder: chooseFolder,
                                    onAnswerPerson: { name, isPerson in answerPerson(name, isPerson) },
                                    labeledPaths: labeledPaths)
                     if let labelSummary {
@@ -188,7 +189,7 @@ struct AIClassificationView: View {
                         }
                     }
                     if dryRun.reviewCount > 0 {
-                        Text("\(dryRun.reviewCount) files need review. They stay where they are until you answer in the Correct Folder column.")
+                        Text("\(dryRun.reviewCount) items need review. They stay where they are until you answer in the Correct Folder column.")
                             .font(.caption)
                             .foregroundColor(.orange)
                     } else if filesToMove == 0 {
@@ -337,7 +338,7 @@ struct AIClassificationView: View {
                     .buttonStyle(.bordered)
 
                     if filesToMove > 0 {
-                        Button("Move \(filesToMove) Files") {
+                        Button("Move \(dryRun?.moveSummary ?? "\(filesToMove) files")") {
                             applyPlannedMoves()
                         }
                         .buttonStyle(.borderedProminent)
@@ -572,7 +573,8 @@ struct AIClassificationView: View {
             sourceFolder: sourceFolder,
             classificationManager: manager,
             profile: profileStore.profile,
-            knownPeople: profileStore.knownPeople
+            knownPeople: profileStore.knownPeople,
+            folderDecisions: .shared
         )
         activeMover = mover
 
@@ -605,9 +607,9 @@ struct AIClassificationView: View {
                     self.classifiedFiles = files
                     self.dryRun = report
                     self.awaitingConfirmation = true
-                    self.addActivity("Dry run ready: \(report.moveCount) of \(report.rows.count) files would move. Review, export, or confirm.", type: .success)
+                    self.addActivity("Dry run ready: \(report.moveSummary) would move. Review, export, or confirm.", type: .success)
                     if report.reviewCount > 0 {
-                        self.addActivity("\(report.reviewCount) files need review: the folder or the person is not certain, so they stay put until you check them.", type: .warning)
+                        self.addActivity("\(report.reviewCount) items need review: the folder or the person is not certain, so they stay put until you check them.", type: .warning)
                     }
                 }
             } catch is CancellationError {
@@ -707,6 +709,54 @@ struct AIClassificationView: View {
         saveLabel(for: item, category: item.classification.category, subfolder: item.classification.subfolder)
     }
 
+    /// Save the choice, then plan again. Answers already given for other items are kept.
+    private func chooseFolder(_ row: DryRunRow, _ choice: FolderChoice, _ category: String?, _ subfolder: String?) {
+        guard let mover = activeMover, !isRunning else { return }
+        do {
+            try mover.choose(choice, for: row, category: category, subfolder: subfolder)
+        } catch {
+            showError(message: "Could not save your choice: \(error.localizedDescription)")
+            return
+        }
+        isRunning = true
+        awaitingConfirmation = false   // the plan on screen is out of date until this finishes
+        canDismiss = false
+        progress = 0
+        addActivity("\(row.fileName): \(choice.title.lowercased())", type: .info)
+        let known = classifiedFiles
+        runTask = Task {
+            do {
+                let files = try await mover.classifyAll(
+                    reusing: known,
+                    progressCallback: { current, total, fileName, classification in
+                        Task { @MainActor in
+                            self.processedFiles = current
+                            self.totalFiles = total
+                            self.progress = total > 0 ? Double(current) / Double(total) : 0
+                            self.currentFile = fileName
+                            self.currentClassification = classification
+                        }
+                    }
+                )
+                await MainActor.run {
+                    self.classifiedFiles = files
+                    self.rebuildPlan()
+                    self.awaitingConfirmation = true
+                    self.isRunning = false
+                    self.canDismiss = true
+                }
+            } catch {
+                await MainActor.run {
+                    // The old plan no longer matches the saved choice, so it must not be applied.
+                    self.isRunning = false
+                    self.canDismiss = true
+                    self.plannedMoves = []
+                    self.addActivity("Stopped. Run the classification again to see the new plan.", type: .warning)
+                }
+            }
+        }
+    }
+
     /// Save the answer about a new name and apply it to every file in this dry run.
     private func answerPerson(_ name: String, _ isPerson: Bool) {
         guard let mover = activeMover else { return }
@@ -770,7 +820,7 @@ struct AIClassificationView: View {
     private func undo(logAt logURL: URL) {
         do {
             let undo = try AIClassifierMover.undo(logAt: logURL)
-            var parts = ["Restored \(undo.restored) files to their original location."]
+            var parts = ["Restored \(undo.restored) items to their original location."]
             if undo.conflicts > 0 { parts.append("\(undo.conflicts) left in place because the original name is now taken.") }
             if undo.missing > 0 { parts.append("\(undo.missing) were no longer in their organised folder.") }
             if undo.errors > 0 { parts.append("\(undo.errors) could not be moved back.") }
```

Modify `FileOrganizerApp/Views/DryRunListView.swift`:

```diff
--- a/FileOrganizerApp/Views/DryRunListView.swift
+++ b/FileOrganizerApp/Views/DryRunListView.swift
@@ -9,6 +9,9 @@ struct DryRunListView: View {
     var onCorrect: ((DryRunRow, String, String) -> Void)? = nil
     /// When set, the menu also offers "Looks right" to confirm the classifier's answer.
     var onConfirm: ((DryRunRow) -> Void)? = nil
+    /// When set, folder rows get the "Keep together / Sort individually / Leave in place" menu.
+    /// The category and subfolder are those the folder should go to, if known.
+    var onChooseFolder: ((DryRunRow, FolderChoice, String?, String?) -> Void)? = nil
     /// When set, a row with an unknown name asks about it. Called with the name and the user's answer.
     var onAnswerPerson: ((String, Bool) -> Void)? = nil
     /// Source paths the user has already labelled (corrected or confirmed).
@@ -70,7 +73,8 @@ struct DryRunListView: View {
 
             Table(visibleRows) {
                 TableColumn("File Name") { row in
-                    Text(row.fileName).lineLimit(1).truncationMode(.middle).help(row.fileName)
+                    Label(row.title, systemImage: row.kind == .file ? "doc" : "folder")
+                        .lineLimit(1).truncationMode(.middle).help(row.title)
                 }
                 .width(min: 120, ideal: 170)
                 TableColumn("Current Location") { row in
@@ -95,7 +99,9 @@ struct DryRunListView: View {
                 }
                 .width(min: 90, ideal: 150)
                 TableColumn("Correct Folder") { row in
-                    if onCorrect != nil, row.sourcePath != nil {
+                    if row.kind != .file {
+                        if onChooseFolder != nil { folderMenu(for: row) }
+                    } else if onCorrect != nil, row.sourcePath != nil {
                         correctionMenu(for: row)
                     }
                 }
@@ -124,16 +130,45 @@ struct DryRunListView: View {
     }
 
     @ViewBuilder
-    private func correctionMenu(for row: DryRunRow) -> some View {
-        let labeled = row.sourcePath.map(labeledPaths.contains) ?? false
+    private func personQuestion(for row: DryRunRow) -> some View {
+        if let onAnswerPerson, let name = row.suggestedName {
+            Section("Is this about \(name)?") {
+                Button("Yes, file under \(name)") { onAnswerPerson(name, true) }
+                Button("No, not another person") { onAnswerPerson(name, false) }
+            }
+            Divider()
+        }
+    }
+
+    private func folderMenu(for row: DryRunRow) -> some View {
         Menu {
-            if let onAnswerPerson, let name = row.suggestedName {
-                Section("Is this about \(name)?") {
-                    Button("Yes, file under \(name)") { onAnswerPerson(name, true) }
-                    Button("No, not another person") { onAnswerPerson(name, false) }
+            personQuestion(for: row)
+            ForEach(FolderChoice.allCases, id: \.self) { choice in
+                Button(choice.title) { onChooseFolder?(row, choice, row.category, row.subfolder) }
+            }
+            Divider()
+            Menu("Keep together in…") {
+                ForEach(ClassificationConstants.personalDomainCategories, id: \.self) { category in
+                    Section(category) {
+                        ForEach(ClassificationConstants.personalDomainSubfolders[category] ?? [], id: \.self) { sub in
+                            Button(sub) { onChooseFolder?(row, .keepTogether, category, sub) }
+                        }
+                    }
                 }
-                Divider()
             }
+        } label: {
+            Text(row.suggestedName != nil ? "Answer…" : "Folder…").foregroundColor(.accentColor)
+        }
+        .menuStyle(.borderlessButton)
+        .fixedSize()
+        .help("Choose what happens to this folder. Your choice is remembered for later runs.")
+    }
+
+    @ViewBuilder
+    private func correctionMenu(for row: DryRunRow) -> some View {
+        let labeled = row.sourcePath.map(labeledPaths.contains) ?? false
+        Menu {
+            personQuestion(for: row)
             if let onConfirm, row.method != ClassificationMethod.user.rawValue {
                 Button("Looks right") { onConfirm(row) }
                 Divider()
@@ -163,20 +198,20 @@ struct DryRunListView: View {
     }
 
     private var summary: String {
-        var parts = ["\(report.rows.count) files checked", "\(report.moveCount) would move"]
+        var parts = ["\(report.rows.count - report.count(.opened)) items checked", "\(report.moveSummary) would move"]
         if report.reviewCount > 0 { parts.append("\(report.reviewCount) need review") }
         let renamed = report.count(.moveRenamed)
         if renamed > 0 { parts.append("\(renamed) of them renamed to avoid a name clash") }
         let dup = report.count(.alreadyThere)
         if dup > 0 { parts.append("\(dup) skipped: identical copy already there") }
-        let same = report.count(.noChange) + report.count(.noRule)
+        let same = report.count(.noChange) + report.count(.noRule) + report.count(.leftInPlace)
         if same > 0 { parts.append("\(same) stay where they are") }
         return parts.joined(separator: " · ")
     }
 
     private func proposed(_ row: DryRunRow) -> String {
         let folder = DryRunReport.display(row.proposedLocation)
-        return row.proposedName == row.fileName ? folder : "\(folder) as \(row.proposedName)"
+        return row.kind == .set || row.proposedName == row.fileName ? folder : "\(folder) as \(row.proposedName)"
     }
 
     /// Confidence, then why the file was given this folder.
```

- [ ] **Step 2: Build and run every test**

Run: `swift test`
Expected: about 305 tests, 1 skipped, `0 failures`

- [ ] **Step 3: Commit**

```bash
git add FileOrganizerApp/Views/AIClassificationView.swift FileOrganizerApp/Views/DryRunListView.swift
git commit -m "Let the user choose what happens to a folder"
```

---

### Task 9: Try it in the app and update the docs

**Files:**
- Modify: `README.md`
- Modify: `FileOrganizerApp/Docs/Architecture/SUBFOLDER_ANALYSIS.md`
- Modify: `FileOrganizerApp/Docs/Architecture/FOLDER_BUNDLE_DESIGN.md`

- [ ] **Step 1: Make a sample folder**

```bash
D="$(mktemp -d)/Inbox"; mkdir -p "$D/Japan Trip/Photos" "$D/Misc" "$D/Taxes 2023" "$D/Taxes 2024" "$D/Notes and Bits"
touch "$D/Japan Trip/japan hotel.pdf" "$D/Japan Trip/japan budget.xlsx" "$D/Japan Trip/japan map.png" "$D/Japan Trip/japan rail.pdf" "$D/Japan Trip/Photos/IMG_1.jpg"
touch "$D/Misc/invoice a.pdf" "$D/Misc/invoice b.pdf" "$D/Misc/visa form.pdf" "$D/Misc/visa letter.pdf"
touch "$D/Taxes 2023/w2.pdf" "$D/Taxes 2024/w2.pdf" "$D/Notes and Bits/alpha.txt" "$D/Notes and Bits/beta.png"
echo "$D"
```

- [ ] **Step 2: Run the app on it**

Run: `FileOrganizerApp/scripts/run_app.sh`

Open the AI organizer on that folder and choose the rules-only service. Never use a real folder for this check. Confirm in the dry run:

1. `Japan Trip (5 files)` is one row under **Needs Review**. The rules see one theme but do not know where trips go.
2. `Taxes 2023, Taxes 2024 (2 files)` is one row, going to `Finance/Taxes`.
3. `Misc` shows **Opened: different themes**, and its four files have their own rows.
4. `Notes and Bits` is under **Needs Review**.
5. On `Notes and Bits`, **Sort individually** opens it, and the other rows keep their places.
6. On `Japan Trip`, **Leave in place** changes its row to **Left in place**. **Keep together in…** with a folder picked changes it to **Move**.
7. The Move button counts folders and files. Move, then **Undo These Moves**, and the sample folder is back as it was.

- [ ] **Step 3: Update the docs**

In `README.md`, add below the Subfolder Analysis row:

```markdown
| [Keeping Folders Together](FileOrganizerApp/Docs/Architecture/FOLDER_BUNDLE_DESIGN.md) | When folders move whole and when they are opened |
```

In `SUBFOLDER_ANALYSIS.md`, add below the title:

```markdown
> **Superseded for the AI organizer.** It now keeps folders whole until their contents have different themes; see [FOLDER_BUNDLE_DESIGN.md](FOLDER_BUNDLE_DESIGN.md). The keyword organizer still works as described here.
```

In `FOLDER_BUNDLE_DESIGN.md`, change the status line to:

```markdown
**Status:** Approved 2026-12-26. Phases 1 and 2 implemented; phases 3 and 4 are not.
```

- [ ] **Step 4: Commit**

```bash
git add README.md FileOrganizerApp/Docs/Architecture/SUBFOLDER_ANALYSIS.md FileOrganizerApp/Docs/Architecture/FOLDER_BUNDLE_DESIGN.md
git commit -m "Document how folders are kept together"
```
