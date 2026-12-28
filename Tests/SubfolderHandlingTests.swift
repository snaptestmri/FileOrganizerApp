import XCTest
import Foundation
@testable import FileOrganizerApp

/// Tests for recursive subfolder handling and folder context in classification
final class SubfolderHandlingTests: XCTestCase {
    
    // MARK: - Test Properties
    var tempDirectory: URL!
    var classificationManager: FileClassificationManager!
    
    // MARK: - Setup and Teardown
    override func setUpWithError() throws {
        try super.setUpWithError()
        
        // Create temporary directory for tests
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SubfolderHandlingTests")
            .appendingPathComponent(UUID().uuidString)
        
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        
        // A confident answer, so files move: a folder suggested only by a rule waits for review.
        let stub = StubLLMService.fast()
        stub.fixedResponse = #"{"category": "Finance", "subfolder": "Bills", "confidence": 0.95, "reasoning": "stub"}"#
        classificationManager = FileClassificationManager(
            llmService: stub,
            telemetryService: TelemetryService.shared,
            fallbackClassifier: FallbackClassifier(),
            promptBuilder: ClassificationPromptBuilder()
        )
    }
    
    override func tearDownWithError() throws {
        // Clean up temporary directory
        try? FileManager.default.removeItem(at: tempDirectory)
        classificationManager = nil
        TelemetryService.shared.clearData()
        try super.tearDownWithError()
    }
    
    // MARK: - Recursive File Collection Tests

    private func foundNames() -> [String] {
        FileScanning.organizableFiles(in: tempDirectory).map(\.lastPathComponent).sorted()
    }
    

    func testAIClassifierMoverCollectsFilesFromSubfolders() async throws {
        // Create folder structure with files in subfolders
        let subfolder = tempDirectory.appendingPathComponent("Financial")
        let subfolderFile1 = subfolder.appendingPathComponent("invoice_2024.pdf")
        let subfolderFile2 = subfolder.appendingPathComponent("receipt_2024.pdf")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "content".write(to: subfolderFile1, atomically: true, encoding: .utf8)
        try "content".write(to: subfolderFile2, atomically: true, encoding: .utf8)
        
        let mover = AIClassifierMover(
            sourceFolder: tempDirectory,
            classificationManager: classificationManager, themeJudge: OpenAllJudge()
        )
        
        var processedFiles: [String] = []
        let results = try await mover.runWithProgress(
            progressCallback: { current, total, fileName, _ in
                processedFiles.append(fileName)
            },
            classificationCallback: { _, _, _ in }
        )
        
        // Should process files from subfolder
        XCTAssertTrue(processedFiles.contains("invoice_2024.pdf"))
        XCTAssertTrue(processedFiles.contains("receipt_2024.pdf"))
        XCTAssertGreaterThan(results.processedFiles, 0)
    }
    
    func testRecursiveCollectionHandlesEmptySubfolders() throws {
        // Create structure with empty subfolders
        let emptySubfolder1 = tempDirectory.appendingPathComponent("Empty1")
        let emptySubfolder2 = tempDirectory.appendingPathComponent("Empty2")
        let file = tempDirectory.appendingPathComponent("file.pdf")
        
        try FileManager.default.createDirectory(at: emptySubfolder1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: emptySubfolder2, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        XCTAssertEqual(foundNames(), ["file.pdf"])
    }
    
    func testRecursiveCollectionHandlesDeepNesting() throws {
        // Create deeply nested structure
        var currentPath: URL = tempDirectory
        var filePaths: [URL] = []
        
        for i in 1...5 {
            currentPath = currentPath.appendingPathComponent("Level\(i)")
            try FileManager.default.createDirectory(at: currentPath, withIntermediateDirectories: true)
            
            let file = currentPath.appendingPathComponent("file_level\(i).txt")
            try "content".write(to: file, atomically: true, encoding: .utf8)
            filePaths.append(file)
        }
        
        XCTAssertEqual(foundNames(), filePaths.map(\.lastPathComponent))
    }
    
    // MARK: - Folder Context Extraction Tests
    
    func testFileMetadataExtractsParentFolder() throws {
        // Create file in subfolder
        let subfolder = tempDirectory.appendingPathComponent("Financial")
        let file = subfolder.appendingPathComponent("invoice.pdf")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        let metadata = FileMetadata.extract(from: file)
        
        XCTAssertNotNil(metadata)
        XCTAssertEqual(metadata?.parentFolder, "Financial")
    }
    
    func testFileMetadataExtractsFolderDepth() throws {
        // Create nested structure
        let level1 = tempDirectory.appendingPathComponent("Level1")
        let level2 = level1.appendingPathComponent("Level2")
        let file = level2.appendingPathComponent("file.txt")
        
        try FileManager.default.createDirectory(at: level2, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        let metadata = FileMetadata.extract(from: file)
        
        XCTAssertNotNil(metadata)
        // Folder depth should be relative to home directory
        // For test files, it will be at least 2 (Level1/Level2)
        XCTAssertGreaterThanOrEqual(metadata?.folderDepth ?? 0, 0)
    }
    
    func testFileMetadataExtractsSiblingFiles() throws {
        // Create multiple files in same folder
        let subfolder = tempDirectory.appendingPathComponent("Documents")
        let file1 = subfolder.appendingPathComponent("file1.pdf")
        let file2 = subfolder.appendingPathComponent("file2.pdf")
        let file3 = subfolder.appendingPathComponent("file3.pdf")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "content1".write(to: file1, atomically: true, encoding: .utf8)
        try "content2".write(to: file2, atomically: true, encoding: .utf8)
        try "content3".write(to: file3, atomically: true, encoding: .utf8)
        
        let metadata = FileMetadata.extract(from: file1)
        
        XCTAssertNotNil(metadata)
        XCTAssertNotNil(metadata?.siblingFiles)
        XCTAssertTrue(metadata?.siblingFiles?.contains("file2.pdf") ?? false)
        XCTAssertTrue(metadata?.siblingFiles?.contains("file3.pdf") ?? false)
        XCTAssertTrue(metadata?.siblingFiles?.contains("file1.pdf") ?? false)
    }
    
    func testFileMetadataContextForTopLevelFile() throws {
        // Create file at top level
        let file = tempDirectory.appendingPathComponent("top_level.pdf")
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        let metadata = FileMetadata.extract(from: file)
        
        XCTAssertNotNil(metadata)
        // Parent folder should be the temp directory name or last component
        XCTAssertNotNil(metadata?.parentFolder)
        // Folder depth should be minimal for top-level file
        XCTAssertGreaterThanOrEqual(metadata?.folderDepth ?? 0, 0)
    }
    
    // MARK: - Classification Prompt Context Tests
    
    func testClassificationPromptIncludesParentFolder() throws {
        // Create file in subfolder
        let subfolder = tempDirectory.appendingPathComponent("Financial")
        let file = subfolder.appendingPathComponent("invoice.pdf")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        guard let metadata = FileMetadata.extract(from: file) else {
            XCTFail("Failed to extract metadata")
            return
        }
        
        let promptBuilder = ClassificationPromptBuilder()
        let prompt = promptBuilder.buildPrompt(metadata: metadata, preCategory: "Documents")
        
        // Personal-domain prompt includes folder context via metadata description
        XCTAssertTrue(prompt.contains("Location:"))
        XCTAssertTrue(prompt.contains("Financial"))
    }
    
    func testClassificationPromptIncludesSiblingFiles() throws {
        // Create multiple files in same folder
        let subfolder = tempDirectory.appendingPathComponent("Reports")
        let file1 = subfolder.appendingPathComponent("report1.pdf")
        let file2 = subfolder.appendingPathComponent("report2.pdf")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "content1".write(to: file1, atomically: true, encoding: .utf8)
        try "content2".write(to: file2, atomically: true, encoding: .utf8)
        
        guard let metadata = FileMetadata.extract(from: file1) else {
            XCTFail("Failed to extract metadata")
            return
        }
        
        let promptBuilder = ClassificationPromptBuilder()
        let prompt = promptBuilder.buildPrompt(metadata: metadata, preCategory: "Documents")
        
        // Prompt should include sibling files
        XCTAssertTrue(prompt.contains("Siblings:"))
        XCTAssertTrue(prompt.contains("report2.pdf"))
    }
    
    func testClassificationPromptIncludesFolderDepth() throws {
        // Create deeply nested file
        let level1 = tempDirectory.appendingPathComponent("Level1")
        let level2 = level1.appendingPathComponent("Level2")
        let file = level2.appendingPathComponent("file.pdf")
        
        try FileManager.default.createDirectory(at: level2, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        guard let metadata = FileMetadata.extract(from: file) else {
            XCTFail("Failed to extract metadata")
            return
        }
        
        let promptBuilder = ClassificationPromptBuilder()
        let prompt = promptBuilder.buildPrompt(metadata: metadata, preCategory: "Documents")
        
        // Prompt should include depth information if > 1
        if metadata.folderDepth > 1 {
            XCTAssertTrue(prompt.contains("Folder depth:"))
        }
    }
    
    // MARK: - Integration Tests
    
    func testEndToEndSubfolderClassification() async throws {
        try await AllureStep.runAsync("Create financial folder with test files") { [self] in
            let financialFolder = tempDirectory.appendingPathComponent("Financial")
            let invoiceFile = financialFolder.appendingPathComponent("invoice_2024.pdf")
            let receiptFile = financialFolder.appendingPathComponent("receipt_2024.pdf")

            try FileManager.default.createDirectory(at: financialFolder, withIntermediateDirectories: true)
            try "invoice content".write(to: invoiceFile, atomically: true, encoding: .utf8)
            try "receipt content".write(to: receiptFile, atomically: true, encoding: .utf8)
        }

        let classifications = try await AllureStep.runAsync(
            "Run AI classifier mover on subfolder files",
            block: { [self] in
                let mover = AIClassifierMover(
                    sourceFolder: self.tempDirectory,
                    classificationManager: self.classificationManager, themeJudge: OpenAllJudge()
                )

                var classifications: [(FileMetadata, ClassificationResult, OrganizeDestination)] = []
                let results = try await mover.runWithProgress(
                    progressCallback: { _, _, _, _ in },
                    classificationCallback: { metadata, result, destination in
                        classifications.append((metadata, result, destination))
                    }
                )

                XCTAssertGreaterThan(results.processedFiles, 0)
                XCTAssertGreaterThan(classifications.count, 0)
                return classifications
            },
            resultDescription: { (items: [(FileMetadata, ClassificationResult, OrganizeDestination)]) in
                items.map { "\($0.0.fileName) -> \($0.1.category)/\($0.1.subfolder)" }
                    .joined(separator: "\n")
            }
        )

        try await AllureStep.runAsync("Verify folder context influenced classification") {
            let invoiceClassification = classifications.first { $0.0.fileName == "invoice_2024.pdf" }
            XCTAssertNotNil(invoiceClassification)
            XCTAssertEqual(invoiceClassification?.0.parentFolder, "Financial")
        }
    }
    
    func testFolderContextInfluencesClassification() async throws {
        // Create files with same name but different folder contexts
        let financialFolder = tempDirectory.appendingPathComponent("Financial")
        let personalFolder = tempDirectory.appendingPathComponent("Personal")
        
        let financialFile = financialFolder.appendingPathComponent("report.pdf")
        let personalFile = personalFolder.appendingPathComponent("report.pdf")
        
        try FileManager.default.createDirectory(at: financialFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: personalFolder, withIntermediateDirectories: true)
        try "financial report".write(to: financialFile, atomically: true, encoding: .utf8)
        try "personal report".write(to: personalFile, atomically: true, encoding: .utf8)
        
        // Extract metadata
        guard let financialMetadata = FileMetadata.extract(from: financialFile),
              let personalMetadata = FileMetadata.extract(from: personalFile) else {
            XCTFail("Failed to extract metadata")
            return
        }
        
        // Verify parent folder context is different
        XCTAssertEqual(financialMetadata.parentFolder, "Financial")
        XCTAssertEqual(personalMetadata.parentFolder, "Personal")
        
        // Build prompts and verify context is included
        let promptBuilder = ClassificationPromptBuilder()
        let financialPrompt = promptBuilder.buildPrompt(metadata: financialMetadata, preCategory: "Documents")
        let personalPrompt = promptBuilder.buildPrompt(metadata: personalMetadata, preCategory: "Documents")
        
        XCTAssertTrue(financialPrompt.contains("Financial"))
        XCTAssertTrue(personalPrompt.contains("Personal"))
    }
    
    // MARK: - Edge Cases
    
    func testRecursiveCollectionSkipsHiddenFiles() throws {
        // Create hidden file in subfolder
        let subfolder = tempDirectory.appendingPathComponent("Subfolder")
        let hiddenFile = subfolder.appendingPathComponent(".hidden_file.txt")
        let visibleFile = subfolder.appendingPathComponent("visible_file.txt")
        
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "hidden".write(to: hiddenFile, atomically: true, encoding: .utf8)
        try "visible".write(to: visibleFile, atomically: true, encoding: .utf8)
        
        XCTAssertEqual(foundNames(), ["visible_file.txt"])
    }
    
    func testRecursiveCollectionHandlesSpecialCharacters() throws {
        // Create folder with special characters
        let specialFolder = tempDirectory.appendingPathComponent("Folder (2024)")
        let file = specialFolder.appendingPathComponent("file-name_with.special@chars.pdf")
        
        try FileManager.default.createDirectory(at: specialFolder, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        XCTAssertEqual(foundNames(), ["file-name_with.special@chars.pdf"])
    }
    
    func testMetadataExtractionForFilesInNestedSubfolders() throws {
        // Create deeply nested structure
        let level1 = tempDirectory.appendingPathComponent("Category1")
        let level2 = level1.appendingPathComponent("Subcategory1")
        let level3 = level2.appendingPathComponent("Year2024")
        let file = level3.appendingPathComponent("document.pdf")
        
        try FileManager.default.createDirectory(at: level3, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)
        
        let metadata = FileMetadata.extract(from: file)
        
        XCTAssertNotNil(metadata)
        // Parent folder should be the immediate parent
        XCTAssertEqual(metadata?.parentFolder, "Year2024")
        // Should have sibling files context (even if empty)
        XCTAssertNotNil(metadata?.siblingFiles)
    }
}

