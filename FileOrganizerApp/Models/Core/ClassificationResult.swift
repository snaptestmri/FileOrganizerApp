import Foundation

/// Classification result from LLM
struct ClassificationResult: Codable, CustomStringConvertible {
    /// Below this the answer is a guess: the file stays put until the user checks it.
    /// Matches the prompt's confidence guide, where under 0.70 means "ambiguous".
    static let reviewThreshold = 0.70

    let category: String
    let subfolder: String
    let confidence: Double  // 0.0 to 1.0
    let reasoning: String?  // Optional explanation
    var method: ClassificationMethod  // Classification method used
    /// Set when no service answered for this file, so it can be asked about again. Never saved.
    var serviceFailure: ServiceFailure? = nil

    struct ServiceFailure: Equatable {
        let message: String
        /// True when every other file would fail the same way, such as a refused key.
        let endsRun: Bool
    }
    
    enum CodingKeys: String, CodingKey {
        case category, subfolder, confidence, reasoning, method
    }
    
    init(category: String, subfolder: String, confidence: Double, reasoning: String? = nil, method: ClassificationMethod = .llm) {
        self.category = category
        self.subfolder = subfolder
        self.confidence = confidence
        self.reasoning = reasoning
        self.method = method
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        category = try container.decode(String.self, forKey: .category)
        subfolder = try container.decode(String.self, forKey: .subfolder)
        confidence = try container.decode(Double.self, forKey: .confidence)
        reasoning = try container.decodeIfPresent(String.self, forKey: .reasoning)
        // method is optional in JSON, default to .llm if missing
        method = (try? container.decode(ClassificationMethod.self, forKey: .method)) ?? .llm
    }
    
    var description: String {
        return """
        Classification Result:
        - Category: \(category)
        - Subfolder: \(subfolder)
        - Confidence: \(String(format: "%.2f", confidence))
        - Method: \(method.rawValue)
        - Reasoning: \(reasoning ?? "N/A")
        """
    }
    
    /// Personal/General is where files go when nothing else fits, so it needs more confidence:
    /// models give "no clear signal" answers around 0.75. The prompt's guide calls 0.80 a clear signal.
    static let defaultFolderReviewThreshold = 0.80

    var needsReview: Bool {
        let isDefaultFolder = category == "Personal" && subfolder == "General"
        return method != .user
            && confidence < (isDefaultFolder ? Self.defaultFolderReviewThreshold : Self.reviewThreshold)
    }

    var destinationPath: String {
        return "\(category)/\(subfolder)"
    }
}

// MARK: - Classification Error

/// Classification errors
enum ClassificationError: LocalizedError {
    case apiError(String)
    case parseError(String)
    /// The LLM named a folder that is not in the taxonomy.
    case unknownFolder(String)
    case unavailable(String)
    
    var errorDescription: String? {
        switch self {
        case .apiError(let message):
            return "API Error: \(message)"
        case .parseError(let message):
            return "Parse Error: \(message)"
        case .unknownFolder(let folder):
            return "LLM suggested \(folder), which is not a valid folder"
        case .unavailable(let message):
            return "Unavailable: \(message)"
        }
    }
}
