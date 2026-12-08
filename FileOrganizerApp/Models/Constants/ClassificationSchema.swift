import Foundation

/// JSON schema for the classifier's answer, sent to Ollama as `format`.
///
/// Ollama turns the schema into a grammar, so the model can only produce one of the
/// valid Category/Subfolder pairs. Previously `format: "json"` allowed any string, and an
/// invented folder name failed validation and silently dropped to the rule-based fallback.
enum ClassificationSchema {

    /// Every valid "Category/Subfolder" pair, in taxonomy order.
    static var validPairs: [(category: String, subfolder: String)] {
        ClassificationConstants.personalDomainCategories.flatMap { category in
            (ClassificationConstants.personalDomainSubfolders[category] ?? []).map { (category, $0) }
        }
    }

    /// Order of the answer's fields on the wire. Ollama's grammar follows the schema's key
    /// order, and it MUST match the prompt's JSON examples: the model copies the examples, and
    /// with "reasoning" anywhere but last it tries to close the object where the grammar
    /// forbids it and loops until it runs out of tokens.
    static let fieldOrder = ["category", "subfolder", "confidence", "reasoning"]

    /// One branch per category, so the subfolder list is the one that belongs to that category.
    static func jsonSchema(maxReasoningLength: Int = 160) -> [String: Any] {
        let branches: [[String: Any]] = ClassificationConstants.personalDomainCategories.map { category in
            [
                "type": "object",
                "properties": [
                    "category": ["type": "string", "enum": [category]],
                    "subfolder": ["type": "string",
                                  "enum": ClassificationConstants.personalDomainSubfolders[category] ?? []],
                    "confidence": ["type": "number", "minimum": 0, "maximum": 1],
                    "reasoning": ["type": "string", "maxLength": maxReasoningLength],
                ],
                "required": fieldOrder,
                "additionalProperties": false,
            ]
        }
        return ["anyOf": branches]
    }

    /// True when `category`/`subfolder` is one of the pairs the schema allows.
    static func allows(category: String, subfolder: String) -> Bool {
        ClassificationConstants.personalDomainSubfolders[category]?.contains(subfolder) ?? false
    }
}
