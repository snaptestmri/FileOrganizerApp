import Foundation

/// Whether Ollama can be used: it must be running and have the model.
enum OllamaStatus: Equatable {
    case ready
    case notRunning
    case modelMissing(String)

    /// Asks the local server, without blocking the caller's thread.
    static func check(baseURL: URL = URL(string: "http://localhost:11434")!,
                      model: String = OllamaLLMService.defaultModel) async -> OllamaStatus {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 1.5
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return .notRunning }
        return OllamaStatus(tags: data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0, model: model)
    }

    /// Reads the answer of `/api/tags`, the list of installed models.
    init(tags: Data, statusCode: Int, model: String) {
        guard statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: tags)) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            self = .notRunning
            return
        }
        // "llama3" is short for "llama3:latest".
        let wanted = model.contains(":") ? model : model + ":latest"
        self = models.contains { $0["name"] as? String == wanted } ? .ready : .modelMissing(model)
    }

    /// What the user has to do. Nil when Ollama can be used.
    var problem: String? {
        switch self {
        case .ready: return nil
        case .notRunning: return "Ollama is not running. Start it, or add an OpenAI or Anthropic API key in Settings."
        case .modelMissing(let model):
            return "Ollama is running, but the model \(model) is not installed. In Terminal, run: ollama pull \(model)"
        }
    }
}
