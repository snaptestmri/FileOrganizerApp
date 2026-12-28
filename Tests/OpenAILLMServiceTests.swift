import XCTest
@testable import FileOrganizerApp

/// The request sent to OpenAI and how its answers are read. Nothing is sent.
final class OpenAILLMServiceTests: XCTestCase {

    private func message(_ json: String, status: Int = 200) -> String {
        do { return "no error: \(try OpenAILLMService.text(from: Data(json.utf8), statusCode: status))" }
        catch { return error.localizedDescription }
    }

    func testRequestSuitsCurrentModels() throws {
        let data = try XCTUnwrap(OpenAILLMService(apiKey: "test-key").makeRequest(prompt: "Where?").httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // gpt-4 and gpt-3.5-turbo were shut down on 2026-10-23.
        XCTAssertEqual(body["model"] as? String, "gpt-5.6-terra")
        // Reasoning models take neither of these.
        for key in ["temperature", "max_tokens"] { XCTAssertNil(body[key], key) }
        XCTAssertEqual(body["reasoning_effort"] as? String, "low")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(body["max_completion_tokens"] as? Int), 2048, "reasoning counts toward the limit")
    }

    func testAnswerIsRead() throws {
        let json = #"{"choices":[{"finish_reason":"stop","message":{"content":"{\"category\":\"Finance\"}"}}]}"#
        XCTAssertEqual(try OpenAILLMService.text(from: Data(json.utf8), statusCode: 200), #"{"category":"Finance"}"#)
    }

    func testErrorsSayWhatWentWrong() {
        XCTAssertEqual(message(#"{"error":{"message":"The model has been deprecated"}}"#, status: 404),
                       "OpenAI request failed (HTTP 404): The model has been deprecated")
        XCTAssertEqual(message("<html>", status: 502), "OpenAI request failed (HTTP 502)")
        XCTAssertEqual(message(#"{"choices":[{"finish_reason":"length","message":{"content":""}}]}"#), "OpenAI's answer was cut off")
        XCTAssertEqual(message(#"{"choices":[{"finish_reason":"stop","message":{"refusal":"I can't help"}}]}"#), "OpenAI declined to answer")
        XCTAssertEqual(message(#"{"choices":[]}"#), "OpenAI's answer had no text")
    }
}
