import XCTest
@testable import FileOrganizerApp

final class ErrorLogTests: XCTestCase {
    private var folder: URL!
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("ErrorLog-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func text(_ name: String = "errors.log") -> String {
        (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    func testErrorsAreKeptWithoutPrivateDetails() throws {
        let log = ErrorLog()
        log.keep(in: folder)
        let missing = folder.appendingPathComponent("Divorce papers.pdf")
        XCTAssertThrowsError(try Data(contentsOf: missing)) { log.record("Reading", $0) }
        log.record("Asking", LLMServiceError.http(401, service: "OpenAI", error: ["message": "Incorrect API key provided: sk-abc123"]))
        log.record("Asking", ClassificationError.parseError("Dear Jane, your diagnosis"))
        let lines = text().split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].contains("Reading: NSCocoaErrorDomain 260"), String(lines[0]))
        XCTAssertTrue(lines[1].hasSuffix("Asking: rejected, HTTP 401"), String(lines[1]))
        for secret in ["Divorce", "sk-abc123", "diagnosis", "Jane"] { XCTAssertFalse(text().contains(secret), secret) }
        let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("errors.log").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testStoppingIsNotAnError() {
        let log = ErrorLog()
        log.keep(in: folder)
        log.record("Asking", CancellationError())
        log.record("Asking", URLError(.cancelled))
        XCTAssertEqual(text(), "")
    }

    func testTheLogStaysSmall() {
        let log = ErrorLog(maxBytes: 200)
        log.keep(in: folder)
        for i in 0..<30 { log.record("Task", "number \(i)") }
        XCTAssertLessThan(text().utf8.count, 300)
        XCTAssertTrue(text().contains("number 29"))
        XCTAssertFalse(text("errors.old.log").isEmpty)
    }

    func testNothingIsWrittenUntilTheAppSaysWhere() {
        let log = ErrorLog()
        log.record("Task", "x")
        XCTAssertNil(log.fileURL)
        XCTAssertNil(ErrorLog.shared.fileURL, "tests must not write to the user's log")
    }
}
