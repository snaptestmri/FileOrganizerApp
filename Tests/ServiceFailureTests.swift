import XCTest
@testable import FileOrganizerApp

/// A service that cannot answer is asked a few times, not once for every file.
final class ServiceFailureTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("Failure-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for i in 0..<60 { try "text \(i)".write(to: root.appendingPathComponent("doc\(i).txt"), atomically: true, encoding: .utf8) }
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    /// Answers call number n with `answer(n)`.
    private final class Scripted: LLMService {
        private let lock = NSLock()
        private var count = 0
        var calls: Int { lock.withLock { count } }
        var answer: (Int) throws -> String
        init(_ answer: @escaping (Int) throws -> String) { self.answer = answer }
        func generateCompletion(prompt: String) async throws -> String {
            try answer(lock.withLock { count += 1; return count })
        }
    }
    private static let good = #"{"category":"Finance","subfolder":"Bills","confidence":0.95,"reasoning":"x"}"#

    private func mover(_ service: LLMService) -> AIClassifierMover {
        let manager = FileClassificationManager(llmService: service)
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager)
    }

    func testRejectedKeyStopsTheRun() async throws {
        let service = Scripted { _ in throw LLMServiceError(message: "HTTP 401: invalid key", kind: .rejected) }
        let mover = mover(service)
        let files = try await mover.classifyAll()
        XCTAssertLessThanOrEqual(service.calls, 10)
        XCTAssertEqual(files.count, 60, "every file is still listed")
        XCTAssertEqual(mover.buildPlan(from: files).report.reviewCount, 60)
        XCTAssertEqual(mover.stoppedAsking, "HTTP 401: invalid key")
        XCTAssertTrue(files.last?.classification.reasoning?.contains("Not sent") == true)
    }

    func testOutageStopsTheRun() async throws {
        let service = Scripted { _ in throw URLError(.cannotConnectToHost) }
        _ = try await mover(service).classifyAll()
        XCTAssertLessThanOrEqual(service.calls, 10)
    }

    func testAFewFailuresDoNotStopTheRun() async throws {
        let service = Scripted { n in if n % 4 == 0 { throw URLError(.timedOut) }; return Self.good }
        let mover = mover(service)
        _ = try await mover.classifyAll()
        XCTAssertEqual(service.calls, 60)
        XCTAssertNil(mover.stoppedAsking)
    }

    /// The service works, only its answers are bad: that is no reason to stop.
    func testUnusableAnswersDoNotStopTheRun() async throws {
        let service = Scripted { _ in "no idea" }
        let files = try await mover(service).classifyAll()
        XCTAssertEqual(service.calls, 60)
        XCTAssertTrue(files.allSatisfy { !$0.isUnanswered })
    }

    func testOnlyUnansweredFilesAreAskedAgain() async throws {
        let service = Scripted { n in if n > 30 { throw URLError(.timedOut) }; return Self.good }
        let mover = mover(service)
        let first = try await mover.classifyAll()
        XCTAssertEqual(first.filter(\.isUnanswered).count, 30)
        let before = service.calls
        service.answer = { _ in Self.good }
        let second = try await mover.classifyAll(reusing: first.filter { !$0.isUnanswered })
        XCTAssertEqual(service.calls - before, 30)
        XCTAssertEqual(second.count, 60)
        XCTAssertFalse(second.contains(where: \.isUnanswered))
        XCTAssertNil(mover.stoppedAsking)
    }

    /// Choosing a folder plans again. That must not send the unanswered files again by itself.
    func testReplanningDoesNotAskAgain() async throws {
        let service = Scripted { _ in throw LLMServiceError(message: "no credit", kind: .rejected) }
        let mover = mover(service)
        let first = try await mover.classifyAll()
        let before = service.calls
        _ = try await mover.classifyAll(reusing: first)
        XCTAssertEqual(service.calls, before)
    }

    func testConfirmedOrCorrectedFilesAreNotUnanswered() async throws {
        let mover = mover(Scripted { _ in throw URLError(.timedOut) })
        let item = try await mover.classifyAll()[0]
        XCTAssertTrue(item.isUnanswered)
        XCTAssertFalse(mover.confirming(item).isUnanswered)
        XCTAssertFalse(mover.correcting(item, category: "Finance", subfolder: "Bills").isUnanswered)
    }

    // MARK: - Trying again

    private func send(_ replies: [(Int, String, [String: String])]) async -> (result: Result<String, Error>, tries: Int, waits: [Double]) {
        var tries = 0, waits: [Double] = []
        do {
            let text = try await CloudRequest.send(wait: { waits.append($0) }, attempt: {
                let reply = replies[min(tries, replies.count - 1)]
                tries += 1
                return (Data(reply.1.utf8), HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: reply.0,
                                                          httpVersion: nil, headerFields: reply.2)!)
            }, read: OpenAILLMService.text)
            return (.success(text), tries, waits)
        } catch { return (.failure(error), tries, waits) }
    }
    private let answer = #"{"choices":[{"finish_reason":"stop","message":{"content":"ok"}}]}"#

    func testBusyServiceIsTriedAgain() async throws {
        let sent = await send([(429, "{}", ["Retry-After": "7"]), (503, "", [:]), (200, answer, [:])])
        XCTAssertEqual(try sent.result.get(), "ok")
        XCTAssertEqual(sent.tries, 3)
        XCTAssertEqual(sent.waits[0], 7)
        XCTAssertGreaterThan(sent.waits[1], 0)
    }

    func testItGivesUp() async {
        let sent = await send([(529, "", [:])])
        XCTAssertEqual(sent.tries, 3)
        XCTAssertThrowsError(try sent.result.get())
    }

    /// Waiting an hour would look like a hang.
    func testLongWaitIsNotWaitedFor() async {
        let sent = await send([(429, "{}", ["Retry-After": "3600"])])
        XCTAssertEqual(sent.tries, 1)
    }

    func testRejectionsAreNotTriedAgain() async {
        for (status, body) in [(401, "{}"), (403, "{}"), (404, "{}"),
                               (429, #"{"error":{"code":"insufficient_quota","message":"no quota"}}"#),
                               (400, #"{"error":{"message":"Your credit balance is too low"}}"#)] {
            let sent = await send([(status, body, [:])])
            XCTAssertEqual(sent.tries, 1, "\(status)")
            guard case .failure(let error) = sent.result else { return XCTFail("no error") }
            XCTAssertEqual((error as? LLMServiceError)?.kind, .rejected, "\(status) \(body)")
        }
    }
}
