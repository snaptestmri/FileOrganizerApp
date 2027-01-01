import Foundation

/// Why a cloud service gave no usable answer.
struct LLMServiceError: LocalizedError, Equatable {
    enum Kind: Equatable {
        /// The key, account or model was refused, so every other file would fail the same way.
        case rejected
        /// Too busy or briefly down. Worth another try.
        case temporary
        /// The service answered, but not in a way that can be used for this file.
        case unusableAnswer
        case other
    }

    let message: String
    let kind: Kind
    var statusCode: Int? = nil
    var errorDescription: String? { message }

    /// `error` is the "error" object of the answer. OpenAI and Anthropic both send one.
    static func http(_ statusCode: Int, service: String, error: [String: Any]?) -> LLMServiceError {
        let message = error?["message"] as? String
        let codes = [error?["code"], error?["type"]].compactMap { $0 as? String }
        let noCredit = codes.contains("insufficient_quota") || codes.contains("billing_error")
            || message?.localizedCaseInsensitiveContains("credit balance") == true
        let kind: Kind
        switch statusCode {
        case _ where noCredit: kind = .rejected
        case 401, 402, 403, 404: kind = .rejected
        case 408, 429, 500...599: kind = .temporary
        default: kind = .other
        }
        return LLMServiceError(message: "\(service) request failed (HTTP \(statusCode))" + (message.map { ": \($0)" } ?? ""), kind: kind, statusCode: statusCode)
    }
}

/// Sends a request to a cloud service, and again when the service is busy or the connection drops.
enum CloudRequest {
    static let maxTries = 3
    /// A longer wait than this would look like the app hangs, so the request fails instead.
    static let longestWait = 30.0

    static func send(_ request: URLRequest, read: (Data, Int) throws -> String) async throws -> String {
        try await send(wait: { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
                       attempt: { try await URLSession.shared.data(for: request) }, read: read)
    }

    /// `wait` and `attempt` are separate so tests need neither time nor a network.
    static func send(
        wait: (Double) async throws -> Void,
        attempt: () async throws -> (Data, URLResponse),
        read: (Data, Int) throws -> String
    ) async throws -> String {
        var tries = 0
        while true {
            tries += 1
            var askedToWait: Double?
            let start = Date()
            do {
                let (data, response) = try await attempt()
                let http = response as? HTTPURLResponse
                DebugLog.shared.write("try \(tries): HTTP \(http?.statusCode ?? 0) after \(DebugLog.seconds(since: start))")
                askedToWait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                return try read(data, http?.statusCode ?? 0)
            } catch {
                // Up to a second extra, so files sent together do not all come back together.
                let delay = askedToWait ?? pow(2, Double(tries)) + Double.random(in: 0..<1)
                guard isTemporary(error), tries < maxTries, delay <= longestWait else { throw error }
                DebugLog.shared.write("try \(tries) failed (\(ErrorLog.describe(error))), next in \(String(format: "%.1f", max(0, delay))) s")
                try await wait(max(0, delay))
            }
        }
    }

    private static func isTemporary(_ error: Error) -> Bool {
        if let error = error as? LLMServiceError { return error.kind == .temporary }
        return [.timedOut, .networkConnectionLost].contains((error as? URLError)?.code)
    }
}
