import XCTest
@testable import FileOrganizerApp

/// Keyword hints match whole words, and never move a file on their own (R3, R4).
final class KeywordHintTests: XCTestCase {

    private func intent(_ name: String) -> String? { FileMetadata.detectIntent(in: name, treatAsFilename: true) }

    func testKeywordsInsideOtherWordsAreIgnored() {
        for name in ["README.md", "leadership.pdf", "Miranda birthday.pdf", "current budget.xlsx", "parent handbook.pdf",
                     "courtesy call.txt", "Marx essay.docx", "spreadsheet.xlsx", "thread dump.txt", "syntax.txt",
                     "photo 110405.jpg"] {
            XCTAssertNil(intent(name), name)
        }
    }

    func testRealKeywordsStillMatch() {
        let expected = [
            "GeicoVehiclePolicy.pdf": "insurance", "2021_Avaya_Year_End_Performance.pdf": "performance_review",
            "Taxes2025.pdf": "tax", "MS_2025_1099-CONS.pdf": "tax", "W2-2023.pdf": "payroll", "2023_W2_tax_form.pdf": "payroll",
            "Roth IRA 2024.pdf": "investment", "Rent_March.pdf": "rent", "H1B approval.pdf": "immigration",
            "EAD card.pdf": "immigration", "Invoices-May.pdf": "invoice", "eStmt_2024-06-05.pdf": "bank_statement",
            "Smith_court_filing.pdf": "court_case", "Aadhaar-Mrinal.pdf": "identity", "lab_3.docx": "course",
        ]
        for (name, want) in expected { XCTAssertEqual(intent(name), want, name) }
    }

    private func classify(_ name: String, answer: String) async throws -> ClassificationResult {
        let stub = StubLLMService.fast()
        stub.fixedResponse = answer
        let manager = FileClassificationManager(llmService: stub)
        manager.enableTelemetry = false
        manager.useFallbackOnFailure = false
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(name)
        try "text".write(to: url, atomically: true, encoding: .utf8)
        return await manager.classifyFile(try XCTUnwrap(FileMetadata.extract(from: url)))
    }

    func testFolderChosenByARuleWaitsForReview() async throws {
        let general = #"{"category":"Personal","subfolder":"General","confidence":0.85,"reasoning":"no clear signal"}"#
        let result = try await classify("Rent March.txt", answer: general)
        XCTAssertEqual(result.destinationPath, "Personal/Rent", "the rule's folder is still offered")
        XCTAssertTrue(result.needsReview)

        let resume = #"{"category":"Career","subfolder":"Resumes","confidence":0.95,"reasoning":"CV"}"#
        let renamed = try await classify("Alex 2024.txt", answer: resume)
        XCTAssertTrue(renamed.needsReview, "the AI said Resumes, a rule said otherwise")
    }

    func testSpellingFixesDoNotHoldAFile() async throws {
        let result = try await classify("a.txt", answer: #"{"category":"finance","subfolder":"taxes","confidence":0.95,"reasoning":"x"}"#)
        XCTAssertEqual(result.destinationPath, "Finance/Taxes")
        XCTAssertFalse(result.needsReview)
    }
}
