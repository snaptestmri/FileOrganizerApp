import Foundation

/// What a planned move carries when it is a whole folder or a numbered set.
struct FolderMove {
    /// One folder, or every member of a set.
    let members: [URL]
    /// Paths of the members within the organized folder.
    let paths: [String]
    let name: String
    let fileCount: Int
    /// Names of the files directly inside the members, used to tell whose folder it is.
    let looseFileNames: [String]
    /// Folder to create around the members, for names like "Disc 1".
    let wrapper: String?
    let theme: ThemeResult
    /// Why it waits for the user. Nil when it may move.
    var hold: String?
    /// What was inside each member when it was planned, to notice later changes.
    let contents: [[String]]

    var isSet: Bool { members.count > 1 }
    var isUnchanged: Bool { zip(members, contents).allSatisfy { FileScanning.contentPaths(of: $0) == $1 } }
}

/// One file or folder the AI run intends to move. Produced by `planMoves`, consumed by `applyMoves`.
/// Planning never touches the disk, so the user can review the list before anything moves.
struct PlannedMove: Identifiable {
    let id = UUID()
    let source: URL
    let metadata: FileMetadata
    let classification: ClassificationResult
    let destination: OrganizeDestination
    let targetFolder: URL
    let relativePath: String
    /// Set when identical content is already in the target folder; this file will be left where it is.
    var existingCopy: URL? = nil
    /// What the classifier said, when the user has since corrected `classification`.
    var predicted: ClassificationResult? = nil
    /// True when the user said the proposed folder is right.
    var confirmed = false
    /// Set when this moves a whole folder.
    var folder: FolderMove? = nil
    /// The user's answer about a region found only in the text. Nil when not asked or not answered.
    var regionAnswer: Bool? = nil

    var fileName: String { folder?.name ?? source.lastPathComponent }
    var isCorrected: Bool { predicted != nil }
    /// No service answered for it, and the user has not placed it either.
    var isUnanswered: Bool { classification.serviceFailure != nil && !confirmed }
    /// A guess nobody has checked: listed in the dry run but never moved.
    var needsReview: Bool { (classification.needsReview || folder?.hold != nil) && !confirmed }
    /// A person found in the name who is not in Known People. Asked about separately,
    /// because agreeing with the folder says nothing about whose file it is.
    var suggestedName: String? { destination.subject.suggestedName }
    /// A region to ask about before it becomes a folder. Agreeing with the whole row also answers it.
    var suggestedRegion: String? {
        destination.location.needsCheck && regionAnswer == nil && !confirmed ? destination.location.pathRegionSegment : nil
    }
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

    /// Extension of the log while a run is moving files. One still there later means the run
    /// was cut short; it holds everything needed to undo the moves that did happen.
    static let inProgressExtension = "jsonl"

    /// Hidden folder inside the organised folder. Hidden, so recursive scans skip it.
    static let directoryName = ".fileorganizer"

    static func directory(in sourceFolder: URL) -> URL {
        sourceFolder.appendingPathComponent(directoryName, isDirectory: true)
    }

    /// A run that can still be undone, at least in part.
    struct Run: Identifiable {
        let url: URL
        let date: Date
        /// Items that can still go back. A folder that moved whole counts once.
        let itemCount: Int
        /// The app quit while the run was moving files.
        let wasInterrupted: Bool
        var id: URL { url }
    }

    /// Every run in `sourceFolder` that can still be undone, newest first.
    static func runs(in sourceFolder: URL) -> [Run] {
        var laterPlaces: Set<String> = []
        var runs: [Run] = []
        for (url, log) in logs(in: directory(in: sourceFolder)) {
            let count = log.entries.filter {
                log.allows($0) && FileManager.default.fileExists(atPath: $0.to) && !laterPlaces.contains(place($0))
            }.count
            if count > 0 {
                runs.append(Run(url: url, date: log.createdAt, itemCount: count,
                                wasInterrupted: url.pathExtension == inProgressExtension))
            }
            laterPlaces.formUnion(log.entries.map(place))
        }
        return runs
    }

    /// Readable logs in `directory`, newest first.
    private static func logs(in directory: URL) -> [(url: URL, log: MoveLog)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("moves-") && ["json", inProgressExtension].contains($0.pathExtension) }
            .compactMap { url in (try? load(from: url)).map { (url, $0) } }
            // The date in the log has no fractions of a second, the one in the name has.
            .sorted { ($0.log.createdAt, $0.url.lastPathComponent) > ($1.log.createdAt, $1.url.lastPathComponent) }
    }

    /// Where later runs put their items. Something there now is theirs, even if this run once used the same place.
    static func placesOfLaterRuns(than url: URL) -> Set<String> {
        let newestFirst = logs(in: url.deletingLastPathComponent())
        return Set(newestFirst.prefix { $0.url.lastPathComponent != url.lastPathComponent }.flatMap { $0.log.entries.map(place) })
    }

    static func place(_ entry: Entry) -> String { URL(fileURLWithPath: entry.to).resolvingSymlinksInPath().path }

    /// Most recent finished run in `sourceFolder` that can still be undone, if any.
    static func latest(in sourceFolder: URL) -> URL? { runs(in: sourceFolder).first { !$0.wasInterrupted }?.url }

    /// Most recent run that never finished and can still be undone, if any.
    static func interrupted(in sourceFolder: URL) -> URL? { runs(in: sourceFolder).first(where: \.wasInterrupted)?.url }

    /// Whether undo may follow `entry`: both ends lie inside the organized folder, outside anything that
    /// belongs to macOS or an app. A downloaded folder can bring its own log, so its paths are not trusted.
    func allows(_ entry: Entry) -> Bool {
        guard let root = Self.realPath(sourceFolder) else { return false }
        return [entry.from, entry.to].allSatisfy { path in
            // The item itself may be a link, which is moved as a link. Only its folder is followed.
            guard !path.split(separator: "/").contains(".."),
                  let folder = Self.realPath((path as NSString).deletingLastPathComponent) else { return false }
            return (folder == root || folder.hasPrefix(root == "/" ? root : root + "/"))
                && !SystemFolders.current.isOffLimits(URL(fileURLWithPath: folder))
        }
    }

    /// `path` with every link followed. Folders that do not exist yet are kept as they are.
    private static func realPath(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        var info = stat()
        // Something is there but cannot be followed, such as a link to nowhere.
        guard lstat(path, &info) != 0, errno == ENOENT,
              let parent = realPath((path as NSString).deletingLastPathComponent) else { return nil }
        return (parent as NSString).appendingPathComponent((path as NSString).lastPathComponent)
    }

    /// Reads a finished log, or an in-progress one (a header line, then one line per move).
    /// The log moves with its folder, so its paths are given for where that folder is now.
    static func load(from url: URL) throws -> MoveLog {
        let log = try read(url)
        let logFolder = url.deletingLastPathComponent()
        guard logFolder.lastPathComponent == directoryName else { return log }
        return log.relocated(to: logFolder.deletingLastPathComponent().path)
    }

    private func relocated(to root: String) -> MoveLog {
        func plain(_ path: String) -> String { path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path }
        let old = plain(sourceFolder)
        guard old != plain(root) else { return self }
        func moved(_ path: String) -> String {
            let path = plain(path)
            return path.hasPrefix(old + "/") ? root + path.dropFirst(old.count) : path
        }
        return MoveLog(createdAt: createdAt, sourceFolder: root,
                       entries: entries.map { Entry(from: moved($0.from), to: moved($0.to)) })
    }

    private static func read(_ url: URL) throws -> MoveLog {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: url)
        guard url.pathExtension == inProgressExtension else {
            return try decoder.decode(MoveLog.self, from: data)
        }
        let lines = data.split(separator: 0x0A)
        var log = try decoder.decode(MoveLog.self, from: Data(lines.first ?? Data()))
        // A line cut off by a crash was written before its move started, so skipping it is safe.
        log.entries += lines.dropFirst().compactMap { try? decoder.decode(Entry.self, from: Data($0)) }
        return log
    }

    /// Replaces the log at `url` with this one, in the format its extension calls for.
    func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        // An in-progress log needs its header on a single line.
        encoder.outputFormatting = url.pathExtension == Self.inProgressExtension ? [.sortedKeys] : [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Path for this run's log.
    func url(in sourceFolder: URL, inProgress: Bool) -> URL {
        MoveLog.directory(in: sourceFolder)
            .appendingPathComponent("moves-\(MoveLog.fileStamp(createdAt))")
            .appendingPathExtension(inProgress ? Self.inProgressExtension : "json")
    }

    func write(in sourceFolder: URL) throws -> URL {
        let dir = MoveLog.directory(in: sourceFolder)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = url(in: sourceFolder, inProgress: false)
        try save(to: url)
        return url
    }

    private static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f.string(from: date)
    }
}

/// Records each move on disk before it happens, so a crash partway can still be undone.
private final class MoveJournal {
    let url: URL
    private let handle: FileHandle

    init(for log: MoveLog, in sourceFolder: URL) throws {
        try FileManager.default.createDirectory(at: MoveLog.directory(in: sourceFolder), withIntermediateDirectories: true)
        url = log.url(in: sourceFolder, inProgress: true)
        try log.save(to: url)
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x0A]))
    }

    func willMove(_ entry: MoveLog.Entry) throws {
        var line = try JSONEncoder().encode(entry)
        line.append(0x0A)
        try handle.write(contentsOf: line)
    }

    /// Swap the journal for the finished log. If that cannot be written, the journal is kept.
    func finish(with log: MoveLog, in sourceFolder: URL) -> URL? {
        try? handle.close()
        guard !log.entries.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        guard let finished = try? log.write(in: sourceFolder) else { return url }
        try? FileManager.default.removeItem(at: url)
        return finished
    }
}

struct UndoResults {
    enum Reason {
        /// No longer where the run put it: moved, renamed or deleted since.
        case missing
        /// Another item is at the original place.
        case nameTaken
        /// The item there now was put there by a later run, which has to be undone first.
        case laterRun
        /// The log points outside the organized folder, where undo never goes.
        case outside
        case failed(String)

        /// Without the message of `failed`, which can name files.
        var logText: String {
            switch self {
            case .missing: return "it is no longer there"
            case .nameTaken: return "another item is at the original place"
            case .laterRun: return "a later run used the same place"
            case .outside: return "the log points outside the folder"
            case .failed: return "it failed"
            }
        }
    }

    /// An item that did not go back. It stays in the log, so undo can be tried again.
    struct Skipped {
        let name: String
        /// Folder the run put it in, and its original place, within the organized folder.
        let folder: String
        let original: String
        let reason: Reason

        var message: String {
            switch reason {
            case .missing: return "\(name): no longer in \(folder)"
            case .nameTaken: return "\(name): stays in \(folder), because another item is now at \(original)"
            case .laterRun: return "\(name): a later run used the same place in \(folder). Undo that run first"
            case .outside: return "\(name): skipped, because the log points outside this folder"
            case .failed(let problem): return "\(name): could not be moved back from \(folder): \(problem)"
            }
        }
    }

    let restored: Int
    let skipped: [Skipped]

    private func count(_ reasons: Reason...) -> Int { skipped.filter { reasons.contains($0.reason) }.count }
    var missing: Int { count(.missing) }
    var conflicts: Int { count(.nameTaken) }
    var refused: Int { count(.outside) }
}

extension UndoResults.Reason: Equatable {}

/// File mover that uses AI/LLM classification instead of keywords.
///
/// Two-step use from the UI: `planMoves` (classify only, no disk changes) → user reviews →
/// `applyMoves` (moves files and writes a `MoveLog`) → optionally `undo(logAt:)`.
class AIClassifierMover {
    let sourceFolder: URL
    let baseTargetFolder: URL
    let classificationManager: FileClassificationManager
    private(set) var profile: UserProfile
    private(set) var knownPeople: [KnownPerson]
    let themeJudge: ThemeJudge
    /// The user's saved folder choices. Nil keeps no choices.
    let folderDecisions: FolderDecisionStore?
    /// Ask about files that are already in a Category/Subfolder folder too. Normally they stay where
    /// they are: asking again costs money and could undo what the user filed by hand.
    var rechecksFiledFiles = false
    /// Folders the last `classifyAll` opened or left alone, for the dry run.
    private(set) var folderPlan = FolderPlan()
    /// Why the last `classifyAll` stopped asking the AI before the end. Nil when it asked about everything.
    private(set) var stoppedAsking: String?
    /// Asked before anything is sent, with everything the AI would be asked about. False sends nothing.
    var confirmSending: (([FileMetadata]) async -> Bool)?
    /// Why the rest of the current `classifyAll` is not sent. Nil while it is.
    private var notSending: String?
    /// Numbers that stand for paths in the debug log.
    private var logNumbers: [String: Int] = [:]
    /// Items in a row without any answer after which the service counts as down.
    private static let failuresBeforeStopping = 5

    init(
        sourceFolder: URL,
        classificationManager: FileClassificationManager,
        profile: UserProfile = UserProfile(),
        knownPeople: [KnownPerson] = [],
        themeJudge: ThemeJudge = RuleThemeJudge(),
        folderDecisions: FolderDecisionStore? = nil
    ) {
        self.sourceFolder = sourceFolder
        self.baseTargetFolder = sourceFolder
        self.classificationManager = classificationManager
        var p = profile
        p.syncDerivedFields()
        self.profile = p
        self.knownPeople = knownPeople
        self.themeJudge = themeJudge
        self.folderDecisions = folderDecisions
    }

    private var filingStructure: FilingStructure {
        let root = profile.othersRootFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return FilingStructure(
            pairs: ClassificationSchema.validPairs,
            othersRoot: root.isEmpty ? "Others" : root,
            regions: Set(RegionCatalog.rules.map(\.slug) + knownPeople.compactMap(\.regionSlug))
        )
    }

    // MARK: - Plan (no disk changes)

    /// Classify every file and work out where it would go. Nothing is moved or created.
    func planMoves(
        progressCallback: @escaping (Int, Int, String, String?) -> Void,
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void
    ) async throws -> [PlannedMove] {
        try await planWithDryRun(progressCallback: progressCallback, classificationCallback: classificationCallback).plan
    }

    /// Dry run: classify every file and report its name, current location and proposed
    /// location, plus the moves a real run would make. Nothing is moved or created.
    func planWithDryRun(
        progressCallback: @escaping (Int, Int, String, String?) -> Void = { _, _, _, _ in },
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void = { _, _, _ in }
    ) async throws -> (plan: [PlannedMove], report: DryRunReport) {
        let files = try await classifyAll(progressCallback: progressCallback,
                                           classificationCallback: classificationCallback)
        return buildPlan(from: files)
    }

    /// Decide which folders stay whole, then classify each folder and each loose file.
    /// One entry per item, including files already in place. Pass the entries of an earlier
    /// call as `known` to keep their answers after a folder choice changes.
    func classifyAll(
        reusing known: [PlannedMove] = [],
        progressCallback: @escaping (Int, Int, String, String?) -> Void = { _, _, _, _ in },
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void = { _, _, _ in }
    ) async throws -> [PlannedMove] {
        let start = Date()
        DebugLog.shared.write("Run started: \(classificationManager.serviceName), \(known.count) earlier answers")
        do {
            let items = try await classifyItems(reusing: known, progressCallback: progressCallback,
                                                classificationCallback: classificationCallback)
            DebugLog.shared.write("Run finished: \(items.count) items, \(items.filter(\.isUnanswered).count) without an answer, \(DebugLog.seconds(since: start))")
            return items
        } catch {
            DebugLog.shared.write("Run ended early: \(error is CancellationError ? "stopped or not sent" : ErrorLog.describe(error)), \(DebugLog.seconds(since: start))")
            throw error
        }
    }

    /// The item's name in the debug log. It stays the same for as long as this mover is used.
    private func logName(of url: URL) -> String {
        let number = logNumbers[url.path] ?? logNumbers.count + 1
        logNumbers[url.path] = number
        return "item \(number)"
    }

    private func logReading(of file: URL, metadata: FileMetadata?, since start: Date) {
        guard DebugLog.shared.isOn else { return }
        // A made-up type holds the file's ending, which can be anything.
        let type = metadata?.fileType.map { $0.hasPrefix("dyn.") ? "unknown" : $0 } ?? "unknown"
        let outcome: String
        if let text = metadata?.contentPreview {
            outcome = "\(text.count) characters of text"
        } else if metadata == nil {
            outcome = "NOT READ, its details are not available"
        } else if !FileManager.default.isReadableFile(atPath: file.path) {
            outcome = "no text, no permission to read it"
        } else {
            outcome = metadata?.fileSize == 0 ? "no text, it is empty" : "no text found"
        }
        DebugLog.shared.write("\(logName(of: file)): type \(type), \(outcome), \(DebugLog.seconds(since: start))")
    }

    private func logReview(of item: PlannedMove) {
        guard DebugLog.shared.isOn else { return }
        var reasons: [String] = []
        if item.isUnanswered {
            reasons.append("no answer")
        } else if item.classification.needsReview, !item.confirmed {
            reasons.append("low confidence or an unusable answer")
        }
        if item.folder?.hold != nil, !item.confirmed { reasons.append("the folder needs a choice") }
        if item.suggestedName != nil { reasons.append("a person who is not known") }
        if item.suggestedRegion != nil { reasons.append("a region that is not certain") }
        if !reasons.isEmpty { DebugLog.shared.write("\(logName(of: item.source)): held for review, \(reasons.joined(separator: ", "))") }
    }

    private func classifyItems(
        reusing known: [PlannedMove],
        progressCallback: @escaping (Int, Int, String, String?) -> Void,
        classificationCallback: @escaping (FileMetadata, ClassificationResult, OrganizeDestination) -> Void
    ) async throws -> [PlannedMove] {
        let tree = FolderTree.read(sourceFolder, structure: filingStructure)
        let planner = FolderPlanner(judge: themeJudge, decisions: folderDecisions?.decisions(for: sourceFolder) ?? [:])
        let folderPlan = await planner.plan(tree)
        self.folderPlan = folderPlan

        let knownFiles = Dictionary(known.filter { $0.folder == nil }.map { ($0.source.path, $0) }, uniquingKeysWith: { $1 })
        let knownFolders = Dictionary(known.compactMap { item in item.folder.map { ($0.paths, item) } }, uniquingKeysWith: { $1 })
        var all: [PlannedMove] = folderPlan.looseFiles.compactMap { knownFiles[$0.path] }

        var fileMetadata: [(URL, FileMetadata)] = []
        for file in folderPlan.looseFiles where knownFiles[file.path] == nil {
            try Task.checkCancellation()
            let start = Date()
            let extracted = FileMetadata.extract(from: file, includePreview: true, maxPreviewLength: 500)
            logReading(of: file, metadata: extracted, since: start)
            if let metadata = extracted {
                if let item = filedEntry(source: file, metadata: metadata) {
                    all.append(item)
                } else {
                    fileMetadata.append((file, metadata))
                }
            }
        }

        let totalFiles = fileMetadata.count + folderPlan.bundles.count
        var processed = 0

        let toSend = folderPlan.bundles
            .filter { asksAI(about: $0, known: knownFolders[$0.members.map(\.path)]) }.map(Self.metadata(for:))
            + fileMetadata.map(\.1).filter { classificationManager.savedAnswer(for: $0) == nil }
        stoppedAsking = nil
        notSending = nil
        DebugLog.shared.write("Found \(folderPlan.looseFiles.count) loose files and \(folderPlan.bundles.count) whole folders; \(folderPlan.opened.count) folders opened, \(folderPlan.leftInPlace.count) left alone; \(toSend.count) items to ask about")
        if !toSend.isEmpty, let confirmSending, await !confirmSending(toSend) {
            // Without earlier answers there is nothing to show. With them, the new items wait for "Ask Again".
            if known.isEmpty { throw CancellationError() }
            notSending = "Not sent to the AI, because you chose not to"
            DebugLog.shared.write("Sending was declined; earlier answers are kept")
        }
        try Task.checkCancellation()

        func stop(_ message: String) {
            stoppedAsking = message
            notSending = "Not sent to the AI, which stopped answering: \(message)"
            ErrorLog.shared.record("Asking the AI", "stopped before the end of the run")
        }
        var failuresInARow = 0
        /// Asking on after the service refused, or went quiet, only costs time and money.
        func check(_ results: [ClassificationResult]) {
            let failures = results.compactMap(\.serviceFailure)
            if let refusal = failures.first(where: \.endsRun) { return stop(refusal.message) }
            if results.contains(where: { $0.serviceFailure == nil && $0.method != .user }) { failuresInARow = 0; return }
            failuresInARow += failures.count
            if failuresInARow >= Self.failuresBeforeStopping { stop(failures.last?.message ?? "no answer") }
        }

        for bundle in folderPlan.bundles {
            try Task.checkCancellation()
            let known = knownFolders[bundle.members.map(\.path)]
            let item = await DebugLog.$item.withValue(logName(of: bundle.members[0].url)) { await entry(for: bundle, known: known) }
            logReview(of: item)
            // Stopped requests come back as failures, not as errors. They must not become a dry run.
            try Task.checkCancellation()
            if known == nil, notSending == nil { check([item.classification]) }
            all.append(item)
            processed += 1
            progressCallback(processed, totalFiles, item.fileName, item.relativePath)
            classificationCallback(item.metadata, item.classification, item.destination)
        }

        let batchSize = 10
        for batchStart in stride(from: 0, to: fileMetadata.count, by: batchSize) {
            try Task.checkCancellation()
            let batchEnd = min(batchStart + batchSize, fileMetadata.count)
            let batch = Array(fileMetadata[batchStart..<batchEnd])
            let classifications: [ClassificationResult]
            if let notSending {
                classifications = batch.map { classificationManager.resultWithoutAsking(for: $0.1, because: notSending) }
            } else {
                classifications = await classificationManager.classifyFiles(batch.map { $0.1 }, items: batch.map { logName(of: $0.0) })
                check(classifications)
            }
            try Task.checkCancellation()

            for (index, (fileURL, metadata)) in batch.enumerated() {
                processed += 1
                guard index < classifications.count else {
                    progressCallback(processed, totalFiles, fileURL.lastPathComponent, nil)
                    continue
                }
                let item = entry(source: fileURL, metadata: metadata, classification: classifications[index])
                logReview(of: item)
                progressCallback(processed, totalFiles, fileURL.lastPathComponent, item.relativePath)
                classificationCallback(metadata, item.classification, item.destination)
                all.append(item)
            }
        }
        return all
    }

    /// Turn classified files into the moves a real run would make and the dry-run report.
    /// Low-confidence files and files that may be about someone new are reported as held
    /// and left out of the moves.
    /// Pure apart from reading the disk to spot identical copies; nothing is changed.
    func buildPlan(from files: [PlannedMove]) -> (plan: [PlannedMove], report: DryRunReport) {
        var planner = DryRunPlanner(sourceFolder: sourceFolder)
        var report = DryRunReport(sourceFolder: sourceFolder, createdAt: Date(), rows: [])
        var plan: [PlannedMove] = []

        for item in files {
            var next = planner
            var hold: String?
            var action: DryRunRow.Action
            var landing: URL
            if let folder = item.folder {
                (action, landing, hold) = next.decide(folder: folder, targetFolder: item.targetFolder, confirmed: item.confirmed)
            } else {
                (action, landing) = next.decide(source: item.source, targetFolder: item.targetFolder)
            }
            let askRegion = action.movesFile && item.suggestedRegion != nil
            if item.suggestedName != nil || askRegion || (action.movesFile && (item.needsReview || hold != nil)) {
                // Not moving, so it must not reserve a name in the target folder.
                action = item.suggestedName != nil ? .needsPerson : askRegion ? .needsRegion : .needsReview
                landing = item.targetFolder.appendingPathComponent(item.source.lastPathComponent)
            } else {
                planner = next
            }
            let c = item.classification
            report.rows.append(DryRunRow(
                fileName: item.fileName,
                currentLocation: planner.relativeFolder(of: item.source.deletingLastPathComponent()),
                proposedLocation: planner.relativeFolder(of: landing.deletingLastPathComponent()),
                proposedName: item.folder?.isSet == true ? item.fileName : landing.lastPathComponent,
                action: action,
                category: c.category,
                subfolder: c.subfolder,
                confidence: c.confidence,
                method: c.method.rawValue,
                reason: item.folder.map { [hold ?? $0.hold ?? $0.theme.reason, c.reasoning].compactMap { $0 }.joined(separator: "; ") }
                    ?? c.reasoning,
                sourcePath: item.source.path,
                corrected: item.isCorrected,
                kind: item.folder.map { $0.isSet ? .set : .folder } ?? .file,
                fileCount: item.folder?.fileCount ?? 1,
                folderPaths: item.folder?.paths ?? [],
                suggestedName: item.suggestedName,
                suggestedRegion: askRegion ? item.suggestedRegion : nil
            ))
            if action == .noChange || action.isHeld { continue }
            var move = item
            move.existingCopy = action == .alreadyThere ? landing : nil
            plan.append(move)
        }
        for (nodes, action) in [(folderPlan.opened.map { ($0.node, $0.theme.reason) }, DryRunRow.Action.opened),
                                (folderPlan.leftInPlace.map { ($0.node, $0.reason) }, .leftInPlace)] {
            for (node, reason) in nodes {
                let parent = planner.relativeFolder(of: node.url.deletingLastPathComponent())
                report.rows.append(DryRunRow(
                    fileName: node.name, currentLocation: parent, proposedLocation: parent, proposedName: node.name,
                    action: action, reason: reason, sourcePath: node.url.path,
                    kind: .folder, fileCount: node.fileCount, folderPaths: [node.path]
                ))
            }
        }
        return (plan, report)
    }

    /// The same file filed under a different Category/Subfolder chosen by the user.
    /// Keeps the classifier's original answer in `predicted` so it can be saved as a label.
    func correcting(_ item: PlannedMove, category: String, subfolder: String) -> PlannedMove {
        let original = item.predicted ?? item.classification
        // Picking the classifier's own answer undoes the correction and confirms that answer.
        if original.category == category && original.subfolder == subfolder {
            return confirming(entry(source: item.source, metadata: item.metadata, classification: original, regionAnswer: item.regionAnswer))
        }
        let corrected = ClassificationResult(
            category: category,
            subfolder: subfolder,
            confidence: 1.0,
            reasoning: "corrected by user (was \(original.category)/\(original.subfolder))",
            method: .user
        )
        var updated = entry(source: item.source, metadata: item.metadata, classification: corrected, regionAnswer: item.regionAnswer)
        updated.predicted = original
        return updated
    }

    /// The same file, with the user's answer on whether it is from the region its text mentions.
    func answeringRegion(_ item: PlannedMove, isRight: Bool) -> PlannedMove {
        var updated = entry(source: item.source, metadata: item.metadata, classification: item.classification, regionAnswer: isRight)
        updated.predicted = item.predicted
        updated.confirmed = item.confirmed
        return updated
    }

    /// The same file, approved by the user for the folder it already has.
    func confirming(_ item: PlannedMove) -> PlannedMove {
        var updated = item
        updated.confirmed = true
        return updated
    }

    /// A whole folder is classified once, from its name and a list of what is in it.
    private static func metadata(for bundle: FolderBundle) -> FileMetadata {
        let title = bundle.wrapper ?? bundle.members[0].name
        let inside = bundle.members.flatMap { $0.files.map(\.lastPathComponent) + $0.otherNames + $0.folders.map(\.name) }
        let preview = "Folder about \(bundle.theme.themes.joined(separator: ", ")). Contains: \(inside.joined(separator: ", "))"
        return FileMetadata.folder(named: title, preview: String(preview.prefix(500)), intent: bundle.intent)
    }

    /// Whether `entry(for:known:)` would ask the AI: no choice, earlier answer or saved answer covers the folder.
    private func asksAI(about bundle: FolderBundle, known: PlannedMove?) -> Bool {
        if let category = bundle.decision?.category, let subfolder = bundle.decision?.subfolder,
           ClassificationSchema.allows(category: category, subfolder: subfolder) { return false }
        if let known, known.classification.method != .user { return false }
        return classificationManager.savedAnswer(for: Self.metadata(for: bundle)) == nil
    }

    private func entry(for bundle: FolderBundle, known: PlannedMove?) async -> PlannedMove {
        let metadata = Self.metadata(for: bundle)

        let classification: ClassificationResult
        if let category = bundle.decision?.category, let subfolder = bundle.decision?.subfolder,
           ClassificationSchema.allows(category: category, subfolder: subfolder) {
            classification = ClassificationResult(category: category, subfolder: subfolder, confidence: 1.0,
                                                  reasoning: "you chose this folder", method: .user)
        } else if let known, known.classification.method != .user {
            classification = known.classification
        } else if let notSending {
            classification = classificationManager.resultWithoutAsking(for: metadata, because: notSending)
        } else {
            classification = await classificationManager.classifyFile(metadata)
        }

        let looseNames = bundle.members.flatMap { $0.files.map(\.lastPathComponent) }
        let members = bundle.members.map(\.url)
        let contents = members.map { FileScanning.contentPaths(of: $0) }
        return folderEntry(
            FolderMove(members: members, paths: bundle.members.map(\.path), name: bundle.name,
                       fileCount: bundle.fileCount, looseFileNames: looseNames, wrapper: bundle.wrapper, theme: bundle.theme,
                       hold: contents.contains { $0 == nil } ? "Part of it could not be read" : bundle.hold,
                       contents: contents.map { $0 ?? [] }),
            metadata: metadata, classification: classification, confirmed: bundle.decision?.category != nil
        )
    }

    private func folderEntry(_ folder: FolderMove, metadata: FileMetadata, classification: ClassificationResult,
                             confirmed: Bool) -> PlannedMove {
        let destination = OrganizePlanner.planFolder(
            metadata: metadata, looseFileNames: folder.looseFileNames, classification: classification,
            profile: profile, knownPeople: knownPeople
        )
        var target = OrganizePlanner.targetFolderURL(base: baseTargetFolder, destination: destination, profile: profile)
        var relativePath = destination.relativePath(profile: profile)
        if let wrapper = folder.wrapper {
            target.appendPathComponent(wrapper)
            relativePath += "/" + wrapper
        }
        return PlannedMove(
            source: folder.members[0], metadata: metadata, classification: classification, destination: destination,
            targetFolder: target, relativePath: relativePath, confirmed: confirmed, folder: folder
        )
    }

    /// Save the user's choice for a folder row. Call `classifyAll(reusing:)` afterwards.
    /// Keeping a folder together also accepts `category`/`subfolder` as its place.
    func choose(_ choice: FolderChoice, for row: DryRunRow, category: String? = nil, subfolder: String? = nil) throws {
        guard let folderDecisions else { return }
        let saved = folderDecisions.decisions(for: sourceFolder)
        let separating = row.kind == .set && choice == .sortIndividually
        let theme = folderPlan.opened.first { [$0.node.path] == row.folderPaths }?.theme
            ?? folderPlan.bundles.first { $0.members.map(\.path) == row.folderPaths }?.theme
        try folderDecisions.record(row.folderPaths.map { path in
            FolderDecision(
                root: FolderDecisionStore.key(for: sourceFolder), path: path,
                choice: separating ? nil : choice,
                separate: separating || saved[path]?.separate == true,
                category: choice == .keepTogether ? category : nil,
                subfolder: choice == .keepTogether ? subfolder : nil,
                testedAs: theme?.verdict
            )
        })
    }

    /// Work out every destination again after the profile or Known People changed.
    /// Folders, corrections and confirmations are kept; nothing is classified again.
    func updatingPeople(
        in files: [PlannedMove], profile newProfile: UserProfile, knownPeople newPeople: [KnownPerson]
    ) -> [PlannedMove] {
        profile = newProfile
        profile.syncDerivedFields()
        knownPeople = newPeople
        return files.map { item in
            if let folder = item.folder {
                return folderEntry(folder, metadata: item.metadata, classification: item.classification, confirmed: item.confirmed)
            }
            var updated = entry(source: item.source, metadata: item.metadata, classification: item.classification,
                                regionAnswer: item.regionAnswer)
            updated.predicted = item.predicted
            updated.confirmed = item.confirmed
            return updated
        }
    }

    /// The entry for a file that is already filed. Nil when it is not, or should be looked at anyway.
    private func filedEntry(source: URL, metadata: FileMetadata) -> PlannedMove? {
        guard !rechecksFiledFiles else { return nil }
        let folder = DryRunPlanner(sourceFolder: sourceFolder).relativeFolder(of: source.deletingLastPathComponent())
        guard let place = filingStructure.filing(at: folder.split(separator: "/").map(String.init)) else { return nil }
        // A correction made while the file was here, but never applied, still counts.
        if let answer = classificationManager.savedAnswer(for: metadata), answer.parentFolder == metadata.parentFolder,
           (answer.correctCategory, answer.correctSubfolder) != place { return nil }
        return entry(source: source, metadata: metadata, classification: ClassificationResult(
            category: place.category, subfolder: place.subfolder, confidence: 1.0, reasoning: "already filed here", method: .filed))
    }

    private func entry(source: URL, metadata: FileMetadata, classification: ClassificationResult,
                       regionAnswer: Bool? = nil) -> PlannedMove {
        if classification.method == .filed {
            // It stays, whoever or wherever it is about, so neither is worked out or asked about.
            let folder = source.deletingLastPathComponent()
            return PlannedMove(
                source: source, metadata: metadata, classification: classification,
                destination: OrganizeDestination(
                    classification: classification,
                    subject: SubjectResolution(ownership: .unknown, primarySubjectName: nil, subjectSlug: nil,
                                               confidence: 0, method: .rules, signals: ["already-filed"]),
                    location: LocationResolution(detectedRegionSlug: nil, pathRegionSegment: nil,
                                                 confidence: 0, method: .none, signals: ["already-filed"])),
                targetFolder: folder,
                relativePath: DryRunPlanner(sourceFolder: sourceFolder).relativeFolder(of: folder))
        }
        var destination = OrganizePlanner.plan(
            metadata: metadata,
            classification: classification,
            profile: profile,
            knownPeople: knownPeople
        )
        if destination.location.needsCheck, regionAnswer != true {
            let plain = OrganizeDestination(classification: classification, subject: destination.subject,
                                            location: destination.location.withoutRegionFolder)
            let filed = OrganizePlanner.targetFolderURL(base: baseTargetFolder, destination: plain, profile: profile)
            // A file already in the right folder stays there: asking on every run would help nobody.
            if regionAnswer == false || FileScanning.isSameFolder(source.deletingLastPathComponent(), filed) { destination = plain }
        }
        return PlannedMove(
            source: source,
            metadata: metadata,
            classification: classification,
            destination: destination,
            targetFolder: OrganizePlanner.targetFolderURL(base: baseTargetFolder, destination: destination, profile: profile),
            relativePath: destination.relativePath(profile: profile),
            regionAnswer: regionAnswer
        )
    }

    // MARK: - Apply

    /// Move the planned files and record every move in a `MoveLog` so the run can be undone.
    /// Each move is written to disk before it happens. Throws, with nothing moved, if no log can be made.
    /// Returns the results and the log file URL (nil when nothing moved).
    func applyMoves(
        _ plan: [PlannedMove],
        progressCallback: @escaping (Int, Int, String) -> Void = { _, _, _ in }
    ) throws -> (results: FileMoveResults, logURL: URL?) {
        let startTime = Date()
        let fm = FileManager.default
        var log = MoveLog(createdAt: startTime, sourceFolder: sourceFolder.path, entries: [])
        var journal: MoveJournal?
        var moved = 0
        var skipped = 0
        var errors = 0
        var duplicates = 0

        DebugLog.shared.write("Move started: \(plan.count) items")
        for (i, item) in plan.enumerated() {
            progressCallback(i + 1, plan.count, item.fileName)
            let sources = item.folder?.members ?? [item.source]
            // A folder that changed since the dry run is not the one the user reviewed.
            guard sources.allSatisfy({ fm.fileExists(atPath: $0.path) }), item.folder?.isUnchanged ?? true else {
                DebugLog.shared.write("\(logName(of: item.source)): skipped, it is gone or changed since the dry run")
                skipped += sources.count
                continue
            }
            for source in sources {
                // Re-checked here: an earlier file in this same run may have just put identical content there.
                let target: URL
                switch item.folder == nil ? FileScanning.placement(of: source, in: item.targetFolder)
                                          : FileScanning.folderPlacement(of: source, in: item.targetFolder) {
                case .identicalExists:
                    duplicates += 1
                    DebugLog.shared.write("\(logName(of: source)): left alone, an identical one is already there")
                    continue
                case .moveTo(let url):
                    target = url
                }
                let record = MoveLog.Entry(from: source.path, to: target.path)
                // A category folder can be a link to somewhere else. Undo would not follow it, so neither does this.
                guard log.allows(record) else {
                    errors += 1
                    DebugLog.shared.write("\(logName(of: source)): not moved")
                    print("Not moved, because it would leave the folder: \(item.fileName)")
                    ErrorLog.shared.record("Moving an item", "its category folder leads outside the organized folder")
                    continue
                }
                let activeJournal = try journal ?? MoveJournal(for: log, in: sourceFolder)
                journal = activeJournal
                do {
                    try activeJournal.willMove(record)
                    // Create the folder only now, for a file that is about to arrive.
                    try fm.createDirectory(at: item.targetFolder, withIntermediateDirectories: true)
                    try fm.moveItem(at: source, to: target)
                    log.entries.append(record)
                    moved += 1
                    DebugLog.shared.write("\(logName(of: source)): moved")
                    // Don't leave behind source folders this move emptied.
                    FileScanning.removeEmptyFolders(from: source.deletingLastPathComponent(), upTo: sourceFolder)
                } catch {
                    errors += 1
                    DebugLog.shared.write("\(logName(of: source)): not moved")
                    // Don't leave behind a folder made for a file that never arrived.
                    FileScanning.removeEmptyFolders(from: item.targetFolder, upTo: sourceFolder)
                    print("Error moving file \(item.fileName): \(error.localizedDescription)")
                    ErrorLog.shared.record("Moving an item", error)
                }
            }
        }

        let logURL = journal?.finish(with: log, in: sourceFolder)
        DebugLog.shared.write("Move finished: \(moved) moved, \(skipped) skipped, \(duplicates) already there, \(errors) failed, \(DebugLog.seconds(since: startTime))")
        try? folderDecisions?.forgetMissingFolders(in: sourceFolder)

        let results = FileMoveResults(
            // Like the other counts: a folder counts once, however many files it holds.
            processedFiles: plan.reduce(0) { $0 + ($1.folder?.members.count ?? 1) },
            movedFiles: moved,
            skippedFiles: skipped,
            errorFiles: errors,
            timeTaken: formatTimeInterval(Date().timeIntervalSince(startTime)),
            duplicateFiles: duplicates
        )
        return (results, logURL)
    }

    // MARK: - Undo

    /// Move every file in the log back to where it came from, newest move first.
    /// Never overwrites: if the original location is now taken, that file is left in place.
    /// Never reaches outside the organized folder, whatever the log says.
    @discardableResult
    static func undo(logAt logURL: URL) throws -> UndoResults {
        let log = try MoveLog.load(from: logURL)
        let fm = FileManager.default
        let laterPlaces = MoveLog.placesOfLaterRuns(than: logURL)
        let folders = DryRunPlanner(sourceFolder: URL(fileURLWithPath: log.sourceFolder))
        var restored = 0
        var skipped: [UndoResults.Skipped] = []
        var remaining: [MoveLog.Entry] = []

        let start = Date()
        DebugLog.shared.write("Undo started: \(log.entries.count) items")

        for (index, entry) in log.entries.reversed().enumerated() {
            let current = URL(fileURLWithPath: entry.to)
            let original = URL(fileURLWithPath: entry.from)
            func skip(_ reason: UndoResults.Reason) {
                DebugLog.shared.write("undo \(index + 1): not moved back, \(reason.logText)")
                remaining.append(entry)
                skipped.append(.init(name: current.lastPathComponent,
                                     folder: DryRunReport.display(folders.relativeFolder(of: current.deletingLastPathComponent())),
                                     original: folders.relativeFolder(of: original), reason: reason))
            }
            guard log.allows(entry) else { skip(.outside); continue }
            guard fm.fileExists(atPath: current.path) else {
                // Already back, or never moved because the run was cut short: nothing left to do.
                if fm.fileExists(atPath: original.path) { continue }
                // It may only be away for a while.
                skip(.missing)
                continue
            }
            guard !laterPlaces.contains(MoveLog.place(entry)) else { skip(.laterRun); continue }
            guard !fm.fileExists(atPath: original.path) else { skip(.nameTaken); continue }
            do {
                try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: current, to: original)
                restored += 1
                FileScanning.removeEmptyFolders(from: current.deletingLastPathComponent(), upTo: URL(fileURLWithPath: log.sourceFolder))
            } catch {
                skip(.failed(error.localizedDescription))
                ErrorLog.shared.record("Undoing a move", error)
            }
        }

        // Keep only what could not be undone, so a second undo can retry it.
        if remaining.isEmpty {
            try? fm.removeItem(at: logURL)
        } else {
            var rest = log
            rest.entries = remaining.reversed()
            try? rest.save(to: logURL)
        }

        DebugLog.shared.write("Undo finished: \(restored) moved back, \(skipped.count) not, \(DebugLog.seconds(since: start))")
        return UndoResults(restored: restored, skipped: skipped)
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
            timeTaken: formatTimeInterval(Date().timeIntervalSince(startTime)),
            duplicateFiles: applied.duplicateFiles
        )
    }

    // MARK: - Helpers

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
