import Foundation

/// JSON serialization with a chosen key order.
///
/// Swift dictionaries have no stable order and `JSONSerialization` can only sort keys
/// alphabetically. Ollama builds its output grammar in the schema's key order, so the
/// order is part of the request's meaning. Keys named in `keyOrder` come first, in that
/// order; any other keys follow alphabetically. Output is the same on every call.
enum OrderedJSON {

    struct InvalidObject: Error {}

    static func data(_ value: Any, keyOrder: [String]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(value) else { throw InvalidObject() }
        let rank = Dictionary(uniqueKeysWithValues: keyOrder.enumerated().map { ($1, $0) })
        var out = ""
        try write(value, rank: rank, into: &out)
        return Data(out.utf8)
    }

    private static func write(_ value: Any, rank: [String: Int], into out: inout String) throws {
        switch value {
        case let dict as [String: Any]:
            let keys = dict.keys.sorted { (rank[$0] ?? Int.max, $0) < (rank[$1] ?? Int.max, $1) }
            out += "{"
            for (i, key) in keys.enumerated() {
                if i > 0 { out += "," }
                try write(key, rank: rank, into: &out)
                out += ":"
                try write(dict[key]!, rank: rank, into: &out)
            }
            out += "}"
        case let array as [Any]:
            out += "["
            for (i, item) in array.enumerated() {
                if i > 0 { out += "," }
                try write(item, rank: rank, into: &out)
            }
            out += "]"
        default:
            let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
            out += String(decoding: data, as: UTF8.self)
        }
    }
}
