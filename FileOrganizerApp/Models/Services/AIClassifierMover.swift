import Foundation

/// One file the AI run intends to move. Produced by `planMoves`, consumed by `applyMoves`.
/// Planning never touches the disk, so the user can review the list before anything moves.
struct PlannedMove: Identifiable {
    let id = UUID()
    let source: URL
    let metadata: FileMetadata
    let classification: ClassificationResult
    let destination: OrganizeDestination
    let targetFolder: URL
    let relativePath: String

    var fileName: String { source.lastPathComponent }
}

/// Record of a completed apply, written next to the organised files so the run can be undone.
struct MoveLog: Codable {
    struct Entry: Codable {
        let from: String
        let to: String
    }

    let createdAt: Date
    let sourceFolder: String
    var entries: [Entry]

    /// Hidden folder inside the organised folder. Hidden, so recursive scans skip it.
    static let directoryName = ".fileorganizer"

    static func directory(in sourceFolder: URL) -> URL {
        sourceFolder.appendingPathComponent(directoryName, isDirectory: true)
    }

    /// Most recent log in `sourceFolder`, if any.
    static func latest(in sourceFolder: URL) -> URL? {
        let dir = directory(in: sourceFolder)
        let logs = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return logs
            .filter { $0.lastPathComponent.hasPrefix("moves-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .first
    }

    static func load(from url: URL) throws -> MoveLog {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MoveLog.self, from: Data(contentsOf: url))
    }

    func write(in sourceFolder: URL) throws -> URL {
        let dir = MoveLog.directory(in: sourceFolder)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = MoveLog.fileStamp(createdAt)
        let url = dir.appendingPathComponent("moves-\(stamp).json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
        return url
    }

    private static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f.string(from: date)
    }
}

struct UndoResults {
    let restored: Int
    /// Files no longer at their organised location (moved or deleted since).
    let missing: Int
    /// Original location is occupied by another file, so it was left where it is.
    let conflicts: Int
    let errors: Int
}

/// File mover that uses AI/LLM classification instead of keywords.
///
/// Two-step use from the UI: `planMoves` (classify only, no disk changes) → user reviews →
/// `applyMoves` (moves files and writes a `MoveLog`) → optionally `undo(logAt:)`.
class AIClassifierMover {
    let sourceFolder: URL
    let baseTargetFolder: URL
    let classificationManager: FileClassificationManager
    let profile: UserProfile
    let knownPeople: [KnownPerson]

    init(
        sourceFolder: URL,
        classificationManager: FileClassificationManager,
        profile: UserProfile = UserProfile(),
        knownPeople: [KnownPerson] = []
    ) {
        self.sourceFolder = sourceFolder
        self.baseTargetFolder = sourceFolder
        self.classificationManager = classificationManager
        var p = profile
        p.syncDerivedFields()
        self.profile = p
        self.knownPeople = knownPeople
    }

    // MARK: - Plan (no disk changes)

    /// Classify every file and work out where it would go. Nothing is moved or created.
    func planMoves(
        progressCallback: @escaping (Int, Int, String, String?) -> Void,
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void
    ) async throws -> [PlannedMove] {
        let files = try getAllFilesRecursively(from: sourceFolder)

        var fileMetadata: [(URL, FileMetadata)] = []
        for file in files {
            if let metadata = FileMetadata.extract(from: file, includePreview: true, maxPreviewLength: 500) {
                fileMetadata.append((file, metadata))
            }
        }

        let totalFiles = fileMetadata.count
        var processed = 0
        var plan: [PlannedMove] = []

        let batchSize = 10
        for batchStart in stride(from: 0, to: fileMetadata.count, by: batchSize) {
            try Task.checkCancellation()
            let batchEnd = min(batchStart + batchSize, fileMetadata.count)
            let batch = Array(fileMetadata[batchStart..<batchEnd])
            let classifications = await classificationManager.classifyFiles(batch.map { $0.1 })

            for (index, (fileURL, metadata)) in batch.enumerated() {
                processed += 1
                guard index < classifications.count else {
                    progressCallback(processed, totalFiles, fileURL.lastPathComponent, nil)
                    continue
                }
                let classification = classifications[index]
                let destination = OrganizePlanner.plan(
                    metadata: metadata,
                    classification: classification,
                    profile: profile,
                    knownPeople: knownPeople
                )
                let relativePath = destination.relativePath(profile: profile)
                let targetFolder = OrganizePlanner.targetFolderURL(
                    base: baseTargetFolder,
                    destination: destination,
                    profile: profile
                )

                progressCallback(processed, totalFiles, fileURL.lastPathComponent, relativePath)
                classificationCallback(metadata, classification, destination)

                // Already in the right folder: nothing to do.
                if fileURL.deletingLastPathComponent().standardizedFileURL == targetFolder.standardizedFileURL {
                    continue
                }

                plan.append(PlannedMove(
                    source: fileURL,
                    metadata: metadata,
                    classification: classification,
                    destination: destination,
                    targetFolder: targetFolder,
                    relativePath: relativePath
                ))
            }
        }
        return plan
    }

    // MARK: - Apply

    /// Move the planned files and record every move in a `MoveLog` so the run can be undone.
    /// Returns the results and the log file URL (nil when nothing moved).
    func applyMoves(
        _ plan: [PlannedMove],
        progressCallback: @escaping (Int, Int, String) -> Void = { _, _, _ in }
    ) throws -> (results: FileMoveResults, logURL: URL?) {
        let startTime = Date()
        let fm = FileManager.default
        var log = MoveLog(createdAt: startTime, sourceFolder: sourceFolder.path, entries: [])
        var moved = 0
        var skipped = 0
        var errors = 0

        for (i, item) in plan.enumerated() {
            progressCallback(i + 1, plan.count, item.fileName)
            guard fm.fileExists(atPath: item.source.path) else {
                skipped += 1
                continue
            }
            do {
                try fm.createDirectory(at: item.targetFolder, withIntermediateDirectories: true)
                let target = Self.uniqueDestination(for: item.fileName, in: item.targetFolder)
                try fm.moveItem(at: item.source, to: target)
                log.entries.append(.init(from: item.source.path, to: target.path))
                moved += 1
            } catch {
                errors += 1
                print("Error moving file \(item.fileName): \(error.localizedDescription)")
            }
        }

        let logURL = log.entries.isEmpty ? nil : try log.write(in: sourceFolder)

        let results = FileMoveResults(
            processedFiles: plan.count,
            movedFiles: moved,
            skippedFiles: skipped,
            errorFiles: errors,
            timeTaken: formatTimeInterval(Date().timeIntervalSince(startTime))
        )
        return (results, logURL)
    }

    // MARK: - Undo

    /// Move every file in the log back to where it came from, newest move first.
    /// Never overwrites: if the original location is now taken, that file is left in place.
    @discardableResult
    static func undo(logAt logURL: URL) throws -> UndoResults {
        let log = try MoveLog.load(from: logURL)
        let fm = FileManager.default
        var restored = 0, missing = 0, conflicts = 0, errors = 0
        var remaining: [MoveLog.Entry] = []

        for entry in log.entries.reversed() {
            let current = URL(fileURLWithPath: entry.to)
            let original = URL(fileURLWithPath: entry.from)
            guard fm.fileExists(atPath: current.path) else {
                missing += 1
                continue
            }
            guard !fm.fileExists(atPath: original.path) else {
                conflicts += 1
                remaining.append(entry)
                continue
            }
            do {
                try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: current, to: original)
                restored += 1
                removeIfEmpty(current.deletingLastPathComponent(), stopAt: URL(fileURLWithPath: log.sourceFolder))
            } catch {
                errors += 1
                remaining.append(entry)
            }
        }

        // Keep only what could not be undone, so a second undo can retry it.
        if remaining.isEmpty {
            try? fm.removeItem(at: logURL)
        } else {
            var rest = log
            rest.entries = remaining.reversed()
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? encoder.encode(rest).write(to: logURL, options: .atomic)
        }

        return UndoResults(restored: restored, missing: missing, conflicts: conflicts, errors: errors)
    }

    // MARK: - Plan + apply in one call

    /// Classify and move without a review step. Kept for tests and scripted use;
    /// the UI uses `planMoves` + `applyMoves` so the user confirms first.
    func runWithProgress(
        progressCallback: @escaping (Int, Int, String, String?) -> Void,
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void
    ) async throws -> FileMoveResults {
        let startTime = Date()
        let plan = try await planMoves(
            progressCallback: progressCallback,
            classificationCallback: classificationCallback
        )
        let (applied, _) = try applyMoves(plan)
        return FileMoveResults(
            processedFiles: applied.processedFiles,
            movedFiles: applied.movedFiles,
            skippedFiles: applied.skippedFiles,
            errorFiles: applied.errorFiles,
            timeTaken: formatTimeInterval(Date().timeIntervalSince(startTime))
        )
    }

    // MARK: - Helpers

    /// `name.ext`, or `name_<timestamp>.ext` when that name is already taken.
    static func uniqueDestination(for fileName: String, in folder: URL) -> URL {
        let candidate = folder.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: candidate.path) else { return candidate }

        let timestamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        if let dot = fileName.lastIndex(of: "."), dot != fileName.startIndex {
            let ext = fileName[fileName.index(after: dot)...]
            let base = fileName[..<dot]
            return folder.appendingPathComponent("\(base)_\(timestamp).\(ext)")
        }
        return folder.appendingPathComponent("\(fileName)_\(timestamp)")
    }

    /// Remove folders the run created and undo emptied, walking up but never past `stopAt`.
    private static func removeIfEmpty(_ folder: URL, stopAt root: URL) {
        let fm = FileManager.default
        var dir = folder.standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        while dir.path.hasPrefix(rootPath + "/") {
            let contents = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? ["?"]
            guard contents.allSatisfy({ $0 == ".DS_Store" }) else { return }
            try? fm.removeItem(at: dir)
            dir = dir.deletingLastPathComponent()
        }
    }

    /// Recursively get all files from a directory and its subdirectories (hidden items skipped).
    private func getAllFilesRecursively(from folderURL: URL) throws -> [URL] {
        let fileManager = FileManager.default
        var allFiles: [URL] = []

        func scanDirectory(_ url: URL) throws {
            let contents = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            for item in contents {
                let resourceValues = try? item.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
                if resourceValues?.isRegularFile == true {
                    allFiles.append(item)
                } else if resourceValues?.isDirectory == true {
                    try scanDirectory(item)
                }
            }
        }

        try scanDirectory(folderURL)
        return allFiles
    }

    private func formatTimeInterval(_ interval: TimeInterval) -> String {
        if interval < 1 {
            return String(format: "%.0f ms", interval * 1000)
        } else if interval < 60 {
            return String(format: "%.1f seconds", interval)
        } else {
            let minutes = Int(interval) / 60
            let seconds = Int(interval) % 60
            return "\(minutes)m \(seconds)s"
        }
    }
}
