import Foundation

/// US dollars for a million tokens.
struct TokenPrice: Equatable {
    let input: Double
    let output: Double
}

/// What a run is about to send to a cloud service, shown to the user before anything is sent.
struct CloudSend: Equatable {
    let service: String
    let itemCount: Int
    /// Length of all prompts together.
    let characters: Int
    let price: TokenPrice

    /// Both on the high side, so the bill is seldom a surprise. A short answer with little reasoning is
    /// asked for, but how much a model reasons is up to it.
    private static let charactersPerToken = 3.0
    private static let answerTokens = 400.0

    var cost: Double {
        (Double(characters) / Self.charactersPerToken * price.input + Double(itemCount) * Self.answerTokens * price.output) / 1_000_000
    }

    var title: String { "Send \(itemCount) \(itemCount == 1 ? "item" : "items") to \(service)?" }

    var message: String {
        let amount = cost < 0.01 ? "less than $0.01" : "about " + String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), cost)
        return """
        \(service) receives each item's name, details and up to 500 characters of its text. Settings lists everything that is sent.

        Rough cost: \(amount). The real price depends on \(service)'s current rates. Nothing is moved yet.
        """
    }
}
