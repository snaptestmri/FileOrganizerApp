import XCTest
@testable import FileOrganizerApp

/// The request sent to Claude and how its answers are read. Nothing is sent.
final class AnthropicLLMServiceTests: XCTestCase {

    private func body(_ service: AnthropicLLMService) throws -> [String: Any] {
        let data = try XCTUnwrap(service.makeRequest(prompt: "Where does this go?").httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func text(_ json: String, status: Int = 200) throws -> String {
        try AnthropicLLMService.text(from: Data(json.utf8), statusCode: status)
    }

    private func message(_ json: String, status: Int = 200) -> String {
        do { return "no error: \(try text(json, status: status))" } catch { return error.localizedDescription }
    }

    func testRequestSuitsCurrentModels() throws {
        let body = try body(AnthropicLLMService(apiKey: "test-key"))
        XCTAssertEqual(body["model"] as? String, "claude-sonnet-5-6")
        // Current models answer HTTP 400 when these are sent.
        for key in ["temperature", "top_p", "top_k"] { XCTAssertNil(body[key], key) }
        XCTAssertEqual((body["output_config"] as? [String: String])?["effort"], "low")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(body["max_tokens"] as? Int), 2048, "thinking counts toward the limit")
    }

    func testTextIsFoundAfterThinking() throws {
        let answer = #"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},{"type":"text","text":"{\"category\":\"Finance\"}"}]}"#
        XCTAssertEqual(try text(answer), #"{"category":"Finance"}"#)
    }

    func testErrorsSayWhatWentWrong() {
        let retired = #"{"type":"error","error":{"type":"not_found_error","message":"model: claude-3-sonnet-20240229"}}"#
        XCTAssertEqual(message(retired, status: 404), "Claude request failed (HTTP 404): model: claude-3-sonnet-20240229")
        XCTAssertEqual(message("<html>", status: 502), "Claude request failed (HTTP 502)")
        XCTAssertEqual(message(#"{"stop_reason":"refusal","content":[]}"#), "Claude declined to answer")
        XCTAssertEqual(message(#"{"stop_reason":"max_tokens","content":[{"type":"text","text":"{\"cat"}]}"#), "Claude's answer was cut off")
        XCTAssertEqual(message(#"{"stop_reason":"end_turn","content":[]}"#), "Claude's answer had no text")
    }
}
