import XCTest
@testable import FileOrganizerApp

/// Ollama is usable only when it runs and has the model. No server is contacted.
final class OllamaStatusTests: XCTestCase {
    private func status(_ json: String, code: Int = 200, model: String = "qwen2.5:7b") -> OllamaStatus {
        OllamaStatus(tags: Data(json.utf8), statusCode: code, model: model)
    }

    func testModelMustBeInstalled() {
        XCTAssertEqual(status(#"{"models":[{"name":"llama3:latest"},{"name":"qwen2.5:7b"}]}"#), .ready)
        XCTAssertEqual(status(#"{"models":[{"name":"qwen2.5:14b"}]}"#), .modelMissing("qwen2.5:7b"))
        XCTAssertEqual(status(#"{"models":[]}"#), .modelMissing("qwen2.5:7b"))
        XCTAssertEqual(status(#"{"models":[{"name":"llama3:latest"}]}"#, model: "llama3"), .ready, "no tag means latest")
    }

    func testBadAnswersMeanNotRunning() {
        XCTAssertEqual(status("", code: 500), .notRunning)
        XCTAssertEqual(status("<html>"), .notRunning)
    }

    func testProblemSaysWhatToDo() {
        XCTAssertNil(OllamaStatus.ready.problem)
        XCTAssertEqual(OllamaStatus.notRunning.problem?.contains("not running"), true)
        XCTAssertEqual(OllamaStatus.modelMissing("qwen2.5:7b").problem?.contains("ollama pull qwen2.5:7b"), true)
    }

    func testNothingListeningIsNotRunning() async {
        let status = await OllamaStatus.check(baseURL: URL(string: "http://127.0.0.1:1")!)
        XCTAssertEqual(status, .notRunning)
    }
}
