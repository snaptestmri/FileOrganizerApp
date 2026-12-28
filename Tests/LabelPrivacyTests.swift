import XCTest
@testable import FileOrganizerApp

/// Saved answers recognise a file by its text without keeping the text, and the user can clear them.
final class LabelPrivacyTests: XCTestCase {

    private var file: URL!
    private var store: LabelStore!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        file = fm.temporaryDirectory.appendingPathComponent("LabelPrivacyTests/\(UUID().uuidString)/labels.jsonl")
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        store = LabelStore(fileURL: file)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: file.deletingLastPathComponent()) }

    private func metadata(_ text: String?) -> FileMetadata {
        FileMetadata(
            fileName: "scan.pdf", fileExtension: "pdf", fileNameWithoutExtension: "scan", fullPath: nil, parentFolder: "elsewhere",
            fileSize: 1, fileSizeFormatted: "", creationDate: nil, modificationDate: nil, fileType: nil, mimeType: nil,
            isDirectory: false, isHidden: false, isPackage: false, contentPreview: text, hasTextContent: text != nil,
            siblingFiles: nil, folderDepth: 1, commonPatterns: [], isProjectDirectory: false, hasTemporalName: false,
            detectedIntent: nil, author: nil, keywords: nil, whereFrom: nil)
    }

    private func label(_ text: String?, predictedBy method: ClassificationMethod = .llm) -> ClassificationLabel {
        let answer = ClassificationResult(category: "Personal", subfolder: "Health", confidence: 0.9, reasoning: nil, method: method)
        let item = PlannedMove(source: URL(fileURLWithPath: "/tmp/inbox/scan.pdf"), metadata: metadata(text), classification: answer,
                               destination: OrganizePlanner.plan(metadata: metadata(text), classification: answer, profile: UserProfile()),
                               targetFolder: URL(fileURLWithPath: "/tmp"), relativePath: "Personal/Health")
        return ClassificationLabel(item: item, correctCategory: "Personal", correctSubfolder: "Health")
    }

    private var saved: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    private func recognises(_ text: String?) -> Bool {
        PastAnswers(labels: store.labels(), shareWithLLM: false).answer(for: metadata(text)) != nil
    }

    func testTextIsNotSavedButTheSameTextIsStillRecognised() throws {
        try store.record(label("Diagnosis: private matter"))
        XCTAssertFalse(saved.contains("Diagnosis") || saved.contains("private"))
        XCTAssertTrue(recognises("Diagnosis: private matter"))
        XCTAssertFalse(recognises("Diagnosis: something else"))
        XCTAssertFalse(recognises(nil))
    }

    func testTheSameTextLooksDifferentInEveryAnswer() {
        XCTAssertNotEqual(label("same").textFingerprint, label("same").textFingerprint, "so nobody can look for a known text")
    }

    func testOnlyTheUserCanReadTheFile() throws {
        try store.record(label("a"))
        XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
    }

    /// A line as earlier versions wrote it.
    private let old = #"{"contentPreview":"Diagnosis: old secret","correctCategory":"Personal","correctSubfolder":"Health","fileExtension":"pdf","fileName":"scan.pdf","kind":"confirmation","parentFolder":"inbox","predictedCategory":"Personal","predictedConfidence":0.9,"predictedMethod":"llm","predictedSubfolder":"Health","recordedAt":"2026-12-26T10:00:00Z"}"#

    func testOldAnswersLoseTheirTextAndKeepWorking() throws {
        let cutOff = String(old.prefix(60))
        try "\(old)\nnot json\n\(cutOff)\n".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(store.labels().count, 1)
        XCTAssertFalse(saved.contains("secret"), "also gone from a line that cannot be read")
        XCTAssertTrue(saved.contains("not json"), "a line without text is left alone")
        XCTAssertTrue(recognises("Diagnosis: old secret"))
        XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
    }

    func testSavingAnAnswerAlsoCleansOldOnes() throws {
        try "\(old)\n".write(to: file, atomically: true, encoding: .utf8)
        try store.record(label("new"))
        XCTAssertFalse(saved.contains("secret"))
    }

    func testClearRemovesEverythingAndSavingWorksAfterwards() throws {
        try store.record(label("a"))
        try store.clear()
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        XCTAssertEqual(store.labels(), [])
        XCTAssertNoThrow(try store.clear(), "nothing saved is not an error")
        try store.record(label("b"))
        XCTAssertEqual(store.labels().count, 1)
    }

    func testAccuracyCountsOnlyWhatTheClassifierAnswered() throws {
        try store.record(label("a", predictedBy: .filed))
        XCTAssertEqual(store.accuracy().total, 0)
        try store.record(label("a", predictedBy: .user))
        XCTAssertEqual(store.accuracy().total, 0)
        try store.record(label("a", predictedBy: .llm))
        XCTAssertEqual(store.accuracy().total, 1)
    }
}
