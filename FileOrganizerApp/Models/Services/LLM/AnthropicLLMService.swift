//
//  AnthropicLLMService.swift
//  File Classification System
//
//  Anthropic Claude LLM service implementation.
//

import Foundation

// MARK: - Anthropic Claude LLM Service

class AnthropicLLMService: LLMService {
    /// The one place that names the Claude model: used for filing and for the key test in Settings.
    /// Retirement dates: https://platform.claude.com/docs/en/about-claude/model-deprecations
    static let defaultModel = "claude-sonnet-5-6"

    private let apiKey: String
    private let model: String
    private let maxTokens: Int

    /// - Parameter maxTokens: Includes the model's thinking, which cannot be turned off. Too low
    ///   a limit ends the answer before any text.
    init(apiKey: String, model: String = AnthropicLLMService.defaultModel, maxTokens: Int = 4096) {
        self.apiKey = apiKey
        self.model = model
        self.maxTokens = maxTokens
    }

    func generateCompletion(prompt: String) async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(prompt: prompt))
        return try Self.text(from: data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func makeRequest(prompt: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        // No temperature: current models reject it. Low effort is enough to pick a folder.
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "output_config": ["effort": "low"],
            "messages": [
                ["role": "user", "content": prompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The answer's text, or an error that says what went wrong.
    static func text(from data: Data, statusCode: Int) throws -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        guard (200...299).contains(statusCode) else {
            let message = (json?["error"] as? [String: Any])?["message"] as? String
            throw error(1, "Claude request failed (HTTP \(statusCode))" + (message.map { ": \($0)" } ?? ""))
        }

        switch json?["stop_reason"] as? String {
        case "refusal": throw error(3, "Claude declined to answer")
        case "max_tokens": throw error(4, "Claude's answer was cut off")
        default: break
        }

        // Thinking blocks can come before the text.
        let blocks = json?["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw error(2, "Claude's answer had no text") }
        return text
    }

    private static func error(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "AnthropicLLMService", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
