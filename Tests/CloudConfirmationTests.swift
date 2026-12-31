import XCTest
@testable import FileOrganizerApp

/// Nothing goes to a cloud service before the user has seen how much and said yes.
final class CloudConfirmationTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("CloudConfirm-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt", "c.txt"] { try name.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private final class Counting: LLMService {
        private let lock = NSLock()
        private(set) var calls = 0
        var fails = false
        func generateCompletion(prompt: String) async throws -> String {
            lock.withLock { calls += 1 }
            if fails { throw LLMServiceError(message: "HTTP 401", kind: .rejected) }
            return #"{"category":"Finance","subfolder":"Bills","confidence":0.95,"reasoning":"x"}"#
        }
    }

    private func mover(_ service: LLMService) -> AIClassifierMover {
        let manager = FileClassificationManager(llmService: service)
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false
        return AIClassifierMover(sourceFolder: root, classificationManager: manager)
    }

    func testNothingIsSentBeforeTheAnswer() async throws {
        let service = Counting(), mover = mover(service)
        var asked: [String] = [], callsWhenAsked = -1
        mover.confirmSending = { asked = $0.map(\.fileName).sorted(); callsWhenAsked = service.calls; return true }
        let files = try await mover.classifyAll()
        XCTAssertEqual(asked, ["a.txt", "b.txt", "c.txt"])
        XCTAssertEqual(callsWhenAsked, 0)
        XCTAssertEqual(service.calls, 3)
        XCTAssertEqual(files.count, 3)
    }

    func testNoSendsNothing() async {
        let service = Counting(), mover = mover(service)
        mover.confirmSending = { _ in false }
        do {
            _ = try await mover.classifyAll()
            XCTFail("should stop")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(service.calls, 0)
    }

    func testAskingAgainAsksForTheUnansweredOnlyAndNoKeepsThem() async throws {
        let service = Counting(), mover = mover(service)
        service.fails = true
        var files = try await mover.classifyAll()
        let answered = mover.confirming(files[0])
        XCTAssertEqual(files.filter(\.isUnanswered).count, 3)
        service.fails = false
        let before = service.calls

        var asked = 0
        mover.confirmSending = { asked = $0.count; return false }
        files = try await mover.classifyAll(reusing: [answered])
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(service.calls, before)
        XCTAssertEqual(files.count, 3, "the plan is kept")
        XCTAssertEqual(files.filter(\.isUnanswered).count, 2, "so Ask Again is still offered")
        XCTAssertNil(mover.stoppedAsking)

        mover.confirmSending = { _ in true }
        files = try await mover.classifyAll(reusing: [answered])
        XCTAssertEqual(service.calls, before + 2)
    }

    func testNoQuestionWhenThereIsNothingToSend() async throws {
        let mover = mover(Counting())
        let files = try await mover.classifyAll()
        mover.confirmSending = { _ in XCTFail("nothing to ask"); return false }
        let again = try await mover.classifyAll(reusing: files)
        XCTAssertEqual(again.count, 3)
    }

    func testCostAndWording() {
        let send = CloudSend(service: "OpenAI", itemCount: 100, characters: 900_000, price: TokenPrice(input: 2, output: 12))
        XCTAssertEqual(send.cost, 0.6 + 0.48, accuracy: 0.001)
        XCTAssertEqual(send.title, "Send 100 items to OpenAI?")
        XCTAssertTrue(send.message.contains("about $1.08"))
        let one = CloudSend(service: "Anthropic", itemCount: 1, characters: 100, price: TokenPrice(input: 2, output: 10))
        XCTAssertEqual(one.title, "Send 1 item to Anthropic?")
        XCTAssertTrue(one.message.contains("less than $0.01"))
    }
}
