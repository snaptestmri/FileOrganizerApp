import XCTest
@testable import FileOrganizerApp

final class DebugLogTests: XCTestCase {
    private var root: URL!, logs: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let base = fm.temporaryDirectory.appendingPathComponent("DebugLog-\(UUID().uuidString)")
        root = base.appendingPathComponent("Secretplace")
        logs = base.appendingPathComponent("logs")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() {
        DebugLog.shared.turnOff()
        try? fm.removeItem(at: root.deletingLastPathComponent())
    }

    private func text(_ name: String = "debug.log") -> String {
        (try? String(contentsOf: logs.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    /// Answers by the text in the file.
    private struct Service: LLMService {
        func generateCompletion(prompt: String) async throws -> String {
            if prompt.contains("qqbroken") { throw LLMServiceError.http(429, service: "X", error: ["message": "Secretmessage"]) }
            if prompt.contains("qqodd") { return #"{"category":"Secretcategory","subfolder":"Bills","confidence":0.9,"reasoning":"x"}"# }
            let confidence = prompt.contains("qqdoubt") ? 0.3 : 0.95
            return #"{"category":"Finance","subfolder":"Bills","confidence":\#(confidence),"reasoning":"Secretreason"}"#
        }
    }

    private func mover() -> AIClassifierMover {
        let manager = FileClassificationManager(llmService: Service())
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager)
    }

    func testARunCanBeFollowedWithoutPrivateDetails() async throws {
        for (name, content) in [("Nameone.txt", "Secretcontent qqsure"), ("Nametwo.txt", "Secretcontent qqdoubt"),
                                ("Namethree.txt", "Secretcontent qqbroken"), ("Namefour.txt", "Secretcontent qqodd"),
                                ("Namefive.Secretending", "")] {
            try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        DebugLog.shared.turnOn(in: logs)
        let mover = mover()
        let files = try await mover.classifyAll()
        let applied = try mover.applyMoves(mover.buildPlan(from: files).plan)
        _ = try AIClassifierMover.undo(logAt: XCTUnwrap(applied.logURL))

        let log = text()
        for part in ["Run started: Service", "Found 5 loose files", "5 items to ask about", "answer Finance/Bills, confidence 0.95",
                     "held for review, low confidence", "held for review, no answer", "temporary, HTTP 429",
                     "a rule changed the answer from an unknown folder", "type unknown, no text, it is empty", "Run finished: 5 items",
                     "Move finished: \(applied.results.movedFiles) moved", "Undo finished: \(applied.results.movedFiles) moved back, 0 not"] {
            XCTAssertTrue(log.contains(part), "\(part)\n\(log)")
        }
        for word in ["Secret", "Nameone", "Nametwo", "Namethree", "Namefour", "Namefive", "qq", "dyn.", root.path] {
            XCTAssertFalse(log.localizedCaseInsensitiveContains(word), "\(word)\n\(log)")
        }

        // The same number goes with the file from reading to moving.
        let lines = log.split(separator: "\n").map(String.init)
        let read = try XCTUnwrap(lines.first { $0.contains("type public.plain-text, 20 characters") }, log)
        let item = String(read[try XCTUnwrap(read.range(of: #"item \d+: "#, options: .regularExpression))])
        for step in ["asking the AI", "confidence 0.95", "moved"] {
            XCTAssertTrue(lines.contains { $0.contains(item + step) || ($0.contains(item) && $0.contains(step)) }, "\(step)\n\(log)")
        }

        let mode = try fm.attributesOfItem(atPath: logs.appendingPathComponent("debug.log").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testNothingIsWrittenWhileItIsOff() async throws {
        try "x".write(to: root.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        XCTAssertFalse(DebugLog.shared.isOn)
        var worked = false
        func detail() -> String { worked = true; return "x" }
        DebugLog.shared.write(detail())
        _ = try await mover().classifyAll()
        XCTAssertFalse(worked, "no time spent on text nobody keeps")
        XCTAssertFalse(fm.fileExists(atPath: logs.path))

        DebugLog.shared.turnOn(in: logs)
        DebugLog.shared.turnOff()
        let before = text()
        DebugLog.shared.write("more")
        XCTAssertEqual(text(), before)
    }

    func testRetriesAreRecorded() async throws {
        DebugLog.shared.turnOn(in: logs)
        var tries = 0
        let answer = try await DebugLog.$item.withValue("item 7") {
            try await CloudRequest.send(wait: { _ in }, attempt: {
                tries += 1
                return (Data(), HTTPURLResponse(url: URL(string: "https://x.example")!, statusCode: tries == 1 ? 503 : 200,
                                                httpVersion: nil, headerFields: nil)!)
            }, read: { _, status in
                guard status == 200 else { throw LLMServiceError.http(status, service: "X", error: nil) }
                return "ok"
            })
        }
        XCTAssertEqual(answer, "ok")
        XCTAssertTrue(text().contains("item 7: try 1 failed (temporary, HTTP 503), next in"), text())
        XCTAssertTrue(text().contains("item 7: try 2: HTTP 200"), text())
    }

    func testTheLogStaysSmall() {
        let log = DebugLog(maxBytes: 300)
        log.turnOn(in: logs)
        for i in 0..<30 { log.write("number \(i)") }
        XCTAssertLessThan(text().utf8.count, 400)
        XCTAssertTrue(text().contains("number 29"))
        XCTAssertFalse(text("debug.old.log").isEmpty)
    }
}
