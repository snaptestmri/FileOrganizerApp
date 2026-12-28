//
//  OpenAILLMService.swift
//  File Classification System
//
//  OpenAI LLM service implementation.
//

import Foundation

// MARK: - OpenAI LLM Service

class OpenAILLMService: LLMService {
    /// The one place that names the OpenAI model: used for filing, evaluation and the key test in Settings.
    /// Shutdown dates: https://developers.openai.com/api/docs/deprecations
    static let defaultModel = "gpt-5.6-terra"

    private let apiKey: String
    private let model: String
    private let maxTokens: Int

    /// - Parameter maxTokens: Includes the model's reasoning. Too low a limit ends the answer before any text.
    init(apiKey: String, model: String = OpenAILLMService.defaultModel, maxTokens: Int = 4096) {
        self.apiKey = apiKey
        self.model = model
        self.maxTokens = maxTokens
    }

    func generateCompletion(prompt: String) async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(prompt: prompt))
        return try Self.text(from: data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func makeRequest(prompt: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // No temperature or max_tokens: reasoning models reject them. Low effort is enough to pick a folder.
        let body: [String: Any] = [
            "model": model,
            "max_completion_tokens": maxTokens,
            "reasoning_effort": "low",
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
            throw error(1, "OpenAI request failed (HTTP \(statusCode))" + (message.map { ": \($0)" } ?? ""))
        }

        let choice = (json?["choices"] as? [[String: Any]])?.first
        let message = choice?["message"] as? [String: Any]
        if let refusal = message?["refusal"] as? String, !refusal.isEmpty { throw error(3, "OpenAI declined to answer") }
        switch choice?["finish_reason"] as? String {
        case "content_filter": throw error(3, "OpenAI declined to answer")
        case "length": throw error(4, "OpenAI's answer was cut off")
        default: break
        }
        guard let text = message?["content"] as? String, !text.isEmpty else {
            throw error(2, "OpenAI's answer had no text")
        }
        return text
    }

    private static func error(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "OpenAILLMService", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
