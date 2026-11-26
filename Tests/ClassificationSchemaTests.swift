import XCTest
import Foundation
@testable import FileOrganizerApp

final class ClassificationSchemaTests: XCTestCase {

    func testSchemaListsEveryValidPairAndNothingElse() throws {
        let schema = ClassificationSchema.jsonSchema()
        let branches = try XCTUnwrap(schema["anyOf"] as? [[String: Any]])
        XCTAssertEqual(branches.count, ClassificationConstants.personalDomainCategories.count)

        var pairs = Set<String>()
        for branch in branches {
            let props = try XCTUnwrap(branch["properties"] as? [String: Any])
            let cats = try XCTUnwrap((props["category"] as? [String: Any])?["enum"] as? [String])
            let subs = try XCTUnwrap((props["subfolder"] as? [String: Any])?["enum"] as? [String])
            XCTAssertEqual(cats.count, 1)
            for s in subs { pairs.insert("\(cats[0])/\(s)") }
            XCTAssertEqual(branch["required"] as? [String], ["category", "subfolder", "confidence", "reasoning"])
        }
        XCTAssertEqual(pairs, Set(ClassificationSchema.validPairs.map { "\($0.category)/\($0.subfolder)" }))
        XCTAssertEqual(pairs.count, 36, "6 categories, 36 subfolders")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(schema))
    }

    func testOllamaRequestSendsSchemaAsFormat() throws {
        let body = OllamaLLMService().requestBody(prompt: "hi")
        let format = try XCTUnwrap(body["format"] as? [String: Any])
        XCTAssertNotNil(format["anyOf"], "default request must constrain output to the taxonomy")
        XCTAssertEqual((body["options"] as? [String: Any])?["num_predict"] as? Int, 300)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(body))
    }

    func testEverySchemaBranchSendsFieldsInTheSameOrderCategoryFirst() throws {
        let data = try OllamaLLMService().requestData(prompt: "hi")
        let text = String(decoding: data, as: UTF8.self)
        // Field order inside each branch's "properties", as it appears on the wire.
        var orders = Set<[String]>()
        var rest = Substring(text)
        while let r = rest.range(of: "\"properties\":{") {
            rest = rest[r.upperBound...]
            var keys: [String] = []
            for key in ["category", "confidence", "reasoning", "subfolder"] {
                if let k = rest.range(of: "\"\(key)\":{") { keys.append("\(rest.distance(from: rest.startIndex, to: k.lowerBound))|\(key)") }
            }
            orders.insert(keys.sorted { Int($0.split(separator: "|")[0])! < Int($1.split(separator: "|")[0])! }
                .map { String($0.split(separator: "|")[1]) })
        }
        XCTAssertEqual(orders, [["category", "confidence", "reasoning", "subfolder"]],
                       "all branches must list fields in one order, category first")
    }

    func testPlainJSONFormatStillAvailable() {
        let body = OllamaLLMService(responseFormat: "json").requestBody(prompt: "hi")
        XCTAssertEqual(body["format"] as? String, "json")
    }

    // MARK: - Live check against a local Ollama (skipped when it is not running)

    /// Filenames that previously produced invented or wrong folders.
    static let liveSamples: [(name: String, expected: String)] = [
        ("GeicoVehiclePolicy.pdf", "Personal"),
        ("2021_Avaya_Year_End_Performance_Plan.pdf", "Career"),
        ("Writing Cold Emails to Get Referrals, Interviews, and Jobs.pdf", "Career"),
        ("eStmt_2024-03-31.pdf", "Finance"),
        ("lease_agreement_2023_signed.pdf", "Personal"),
        ("styles.min.css", "Projects"),
        ("Product School PM Certification.pdf", "Career"),
        ("I-94 Official Website - Get Most Recent Response.pdf", "Legal"),
    ]

    private func ollamaRunning() async -> Bool {
        var req = URLRequest(url: URL(string: "http://localhost:11434/api/tags")!)
        req.timeoutInterval = 2
        return ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode == 200
    }

    private func runLive(format: Any) async throws -> (llm: Int, fallback: Int, invalid: [String], correct: Int) {
        let model = ProcessInfo.processInfo.environment["EVAL_MODEL"] ?? "llama3.2:3b"
        let manager = FileClassificationManager(
            llmService: OllamaLLMService(model: model, timeoutInterval: 120, maxRetries: 0, responseFormat: format))
        manager.enableTelemetry = false
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var llm = 0, fallback = 0, correct = 0
        var invalid: [String] = []
        for (name, expected) in Self.liveSamples {
            let url = dir.appendingPathComponent(name)
            try "x".write(to: url, atomically: true, encoding: .utf8)
            let meta = try XCTUnwrap(FileMetadata.extract(from: url))
            let r = await manager.classifyFile(meta)
            if r.method == .llm { llm += 1 } else { fallback += 1 }
            if r.category == expected { correct += 1 }
            if !ClassificationSchema.allows(category: r.category, subfolder: r.subfolder) {
                invalid.append("\(name) → \(r.category)/\(r.subfolder)")
            }
            print("  [\(r.method.rawValue)] \(name) → \(r.category)/\(r.subfolder) (\(String(format: "%.2f", r.confidence)))")
        }
        return (llm, fallback, invalid, correct)
    }

    func testLiveSchemaKeepsAnswersInsideTaxonomy() async throws {
        guard await ollamaRunning() else { throw XCTSkip("Ollama not running on localhost:11434") }

        print("— format: schema")
        let schema = try await runLive(format: ClassificationSchema.jsonSchema())
        print("— format: json (old)")
        let plain = try await runLive(format: "json")
        let n = Self.liveSamples.count
        print("schema: \(schema.correct)/\(n) right category, \(schema.fallback) fell back | json: \(plain.correct)/\(n) right, \(plain.fallback) fell back")

        XCTAssertEqual(schema.invalid, [], "schema output must always be a valid pair")
        XCTAssertGreaterThanOrEqual(schema.correct, plain.correct, "schema must not make answers less accurate")
        XCTAssertGreaterThanOrEqual(schema.llm, plain.llm, "schema should not make the LLM fail more often")
    }
}
