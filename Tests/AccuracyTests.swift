import XCTest
@testable import FileOrganizerApp

/// Scores a classifier against `LabelledFiles`. See Docs/Testing/EVALUATION.md.
final class AccuracyTests: XCTestCase {

    /// Lowest acceptable share of files put in the right folder by the default local model.
    /// A regression alarm, not a goal: qwen2.5:7b scored 0.76 to 0.78 when the set was made, and
    /// answers vary by a file or two between runs. Raise it when the score improves.
    static let ollamaFloor = 0.70

    private let harness = ClassificationEvaluationHarness()

    // MARK: - The labelled set

    func testEveryLabelIsARealFolderAndNamesAreUnique() {
        for file in LabelledFiles.all {
            XCTAssertTrue(ClassificationSchema.allows(category: file.expected.expectedCategory,
                                                      subfolder: file.expected.expectedSubfolder), file.metadata.fileName)
        }
        XCTAssertEqual(Set(LabelledFiles.all.map(\.metadata.fileName)).count, LabelledFiles.all.count)
        XCTAssertGreaterThanOrEqual(LabelledFiles.all.count, 50)
        XCTAssertEqual(Set(LabelledFiles.all.map(\.expected.expectedCategory)),
                       Set(ClassificationConstants.personalDomainCategories))
    }

    func testLabelledFilesAreNotInThePrompt() {
        let prompt = ClassificationPromptBuilder().buildPrompt(metadata: .folder(named: "x", preview: nil), preCategory: nil)
        for file in LabelledFiles.all {
            XCTAssertFalse(prompt.contains(file.metadata.fileName), "\(file.metadata.fileName) would score itself")
        }
    }

    // MARK: - Scoring

    func testScoresCountRightFolderRightCategoryAndUnnoticedMistakes() {
        func row(_ category: String, _ subfolder: String, _ confidence: Double, method: ClassificationMethod = .llm) -> EvaluationRow {
            EvaluationRow(fileName: "f", filePath: "f",
                          result: ClassificationResult(category: category, subfolder: subfolder, confidence: confidence,
                                                       reasoning: nil, method: method),
                          durationMs: 0, expected: ExpectedLabel(expectedCategory: "Finance", expectedSubfolder: "Taxes"))
        }
        let unlabelled = EvaluationRow(fileName: "u", filePath: "u",
                                       result: ClassificationResult(category: "Media", subfolder: "Photos", confidence: 1,
                                                                    reasoning: nil, method: .llm), durationMs: 0)
        let report = EvaluationReport(config: EvaluationConfig(), runLabel: "t", sourceDescription: "t", generatedAt: Date(), rows: [
            row("Finance", "Taxes", 0.9),      // right
            row("Finance", "Bills", 0.9),      // right category, would be moved to the wrong place
            row("Legal", "Contracts", 0.5),    // wrong, but held for review
            row("Personal", "General", 0, method: .fallback),   // no answer: held for review
            unlabelled
        ])
        let score = report.accuracy
        XCTAssertEqual(score?.total, 4)
        XCTAssertEqual(score?.rightFolder, 1)
        XCTAssertEqual(score?.rightCategory, 2)
        XCTAssertEqual(score?.wronglyMoved, 1)
        XCTAssertEqual(score?.held, 2)
    }

    func testNoLabelsMeansNoAccuracyFigure() async {
        let report = await harness.evaluate(labelled: [], config: EvaluationConfig(), llmService: StubLLMService.fast())
        XCTAssertNil(report.accuracy)
    }

    func testAFailingServiceScoresNothingInsteadOfUsingRules() async {
        let files = Array(LabelledFiles.all.prefix(3))
        let report = await harness.evaluate(labelled: files, config: EvaluationConfig(),
                                            llmService: FailingLLMService(errorMessage: "down"))
        XCTAssertEqual(report.accuracy?.rightFolder, 0)
        XCTAssertEqual(report.accuracy?.held, 3)
        XCTAssertEqual(report.rows.map(\.fileName), files.map(\.metadata.fileName))
    }

    // MARK: - Live

    /// Fails when a change to the prompt, the rules after it, or the model makes answers clearly worse.
    func testLiveOllamaAccuracy() async throws {
        let config = EvaluationConfig.fromEnvironment()
        guard await OllamaStatus.check() == .ready else { throw XCTSkip("Ollama or its default model is not available") }
        let report = await harness.evaluate(labelled: LabelledFiles.all, config: config, llmService: config.makeOllamaService())
        report.printAccuracy()
        let score = try XCTUnwrap(report.accuracy)
        XCTAssertGreaterThanOrEqual(score.rightFolderShare, Self.ollamaFloor)
    }
}
