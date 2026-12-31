//
//  FileClassificationManager.swift
//  File Classification System
//
//  A robust file classification system with LLM integration,
//  fallback rule-based classification, and comprehensive telemetry.
//

import Foundation

// MARK: - File Classification Manager

class FileClassificationManager {
    
    // MARK: - Properties
    
    private let llmService: LLMService
    private let telemetryService: TelemetryService
    private let fallbackClassifier: FallbackClassifier
    private let promptBuilder: ClassificationPromptBuilder
    
    var useExamples: Bool = true
    var enableTelemetry: Bool = true
    /// Use rules when the LLM fails. The app turns this off; evaluation and tests use it.
    var useFallbackOnFailure: Bool = true

    /// Always under the review thresholds.
    private static let confidenceForOrders = 0.4

    // MARK: - Initialization
    
    init(
        llmService: LLMService,
        telemetryService: TelemetryService = TelemetryService.shared,
        fallbackClassifier: FallbackClassifier = FallbackClassifier(),
        promptBuilder: ClassificationPromptBuilder = ClassificationPromptBuilder()
    ) {
        self.llmService = llmService
        self.telemetryService = telemetryService
        self.fallbackClassifier = fallbackClassifier
        self.promptBuilder = promptBuilder
        
        self.promptBuilder.useExamples = useExamples
    }
    
    // MARK: - Public Methods

    /// Service and model, for the debug log.
    var serviceName: String { llmService.logName }
    
    /// The user's saved answer for this file, if there is one.
    func savedAnswer(for metadata: FileMetadata) -> ClassificationLabel? { promptBuilder.pastAnswers.answer(for: metadata) }

    /// The result for a file the user already filed. Nil when the AI has to be asked.
    private func savedResult(for metadata: FileMetadata) -> ClassificationResult? {
        savedAnswer(for: metadata).map { label in
            ClassificationResult(
                category: label.correctCategory,
                subfolder: label.correctSubfolder,
                confidence: 1.0,
                reasoning: "you filed this file here before",
                method: .user
            )
        }
    }

    /// A placeholder the user has to check.
    private static func unplaced(_ reason: String, failure: ClassificationResult.ServiceFailure? = nil) -> ClassificationResult {
        var result = ClassificationResult(category: "Personal", subfolder: "General",
                                          confidence: 0,   // held for review
                                          reasoning: reason, method: .fallback)
        result.serviceFailure = failure
        return result
    }

    /// The result for a file that is not sent. `reason` says why.
    func resultWithoutAsking(for metadata: FileMetadata, because reason: String) -> ClassificationResult {
        savedResult(for: metadata) ?? Self.unplaced(reason, failure: .init(message: reason, endsRun: true))
    }

    /// Length of the prompts for `files` together. Prompts are much alike, so a few stand for the rest.
    func promptCharacters(for files: [FileMetadata]) -> Int {
        let sample = files.prefix(20)
        guard !sample.isEmpty else { return 0 }
        let length = sample.reduce(0) { $0 + promptBuilder.buildPrompt(metadata: $1, preCategory: nil).count }
        return length * files.count / sample.count
    }

    /// Nil when the service did answer and only the answer was bad.
    private static func serviceFailure(for error: Error) -> ClassificationResult.ServiceFailure? {
        if error is ClassificationError { return nil }
        let kind = (error as? LLMServiceError)?.kind
        return kind == .unusableAnswer ? nil : .init(message: error.localizedDescription, endsRun: kind == .rejected)
    }

    /// Classify a file using LLM with fallback to rule-based classification
    func classifyFile(_ metadata: FileMetadata) async -> ClassificationResult {
        // The user already said where this file goes.
        if let saved = savedResult(for: metadata) {
            DebugLog.shared.write("saved answer used, AI not asked")
            return saved
        }

        let startTime = Date()
        var llmProblem: String?
        var serviceFailure: ClassificationResult.ServiceFailure?
        var classificationMethod: ClassificationMethod = .llm
        var result: ClassificationResult?
        
        // Determine if category is pre-determined by extension (pass fileName for archive/installer classification)
        let preCategory = fallbackClassifier.determineCategoryFromExtension(metadata.fileExtension, fileName: metadata.fileName)
        
        // Try LLM classification first
        print("🔵 Calling LLM for: \(metadata.fileName)")
        do {
            result = try await classifyWithLLM(metadata: metadata, preCategory: preCategory)
            if let result {
                // The folder is one of the fixed list, checked in `classifyWithLLM`.
                DebugLog.shared.write("answer \(result.category)/\(result.subfolder), confidence \(String(format: "%.2f", result.confidence)), \(DebugLog.seconds(since: startTime))")
                let reason = result.reasoning ?? "(no reasoning provided)"
                print("✅ \(metadata.fileName) → \(result.category)/\(result.subfolder) (\(String(format: "%.2f", result.confidence))) — \(reason)")
            }
            
            if enableTelemetry {
                let duration = Date().timeIntervalSince(startTime)
                telemetryService.recordClassification(
                    method: .llm,
                    success: true,
                    confidence: result?.confidence ?? 0.0,
                    duration: duration,
                    metadata: metadata
                )
            }
        } catch {
            llmProblem = Self.shortReason(for: error)
            ErrorLog.shared.record("Asking the AI", error)
            serviceFailure = Self.serviceFailure(for: error)
            // Provide more helpful error messages
            if let nsError = error as NSError? {
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut {
                    print("⚠️ LLM classification timed out: \(error.localizedDescription)")
                    print("💡 Tip: Ollama may need more time. Try reducing prompt size or using a faster model.")
                } else if nsError.domain == "OllamaLLMService" {
                    print("⚠️ Ollama error: \(error.localizedDescription)")
                    print("💡 Tip: Make sure Ollama is running: 'ollama serve'")
                } else {
                    print("⚠️ LLM classification failed: \(error.localizedDescription)")
                }
            } else {
                print("⚠️ LLM classification failed: \(error)")
            }
            
            if enableTelemetry {
                telemetryService.recordClassification(
                    method: .llm,
                    success: false,
                    confidence: 0.0,
                    duration: Date().timeIntervalSince(startTime),
                    metadata: metadata,
                    error: error.localizedDescription
                )
            }
        }
        
        // Fallback to rule-based classification if LLM fails
        if result == nil && useFallbackOnFailure {
            print("⚡ Using fallback classifier for: \(metadata.fileName)")
            result = fallbackClassifier.classify(metadata)
            classificationMethod = .fallback
            if let result {
                let reason = result.reasoning ?? "(no reasoning provided)"
                print("✅ \(metadata.fileName) → \(result.category)/\(result.subfolder) (\(String(format: "%.2f", result.confidence))) — \(reason)")
            }
            
            if enableTelemetry {
                let duration = Date().timeIntervalSince(startTime)
                telemetryService.recordClassification(
                    method: .fallback,
                    success: true,
                    confidence: result?.confidence ?? 0.0,
                    duration: duration,
                    metadata: metadata
                )
            }
        }
        
        // No answer and no rules: a placeholder the user has to check
        guard let finalResult = result else {
            return Self.unplaced(llmProblem ?? "The AI could not place this file", failure: serviceFailure)
        }
        
        // Add classification method to result
        return ClassificationResult(
            category: finalResult.category,
            subfolder: finalResult.subfolder,
            confidence: finalResult.confidence,
            reasoning: [llmProblem, finalResult.reasoning].compactMap { $0 }.joined(separator: "; used rules: "),
            method: classificationMethod
        )
    }

    /// One line on why the LLM was not used, for the reason shown to the user.
    /// Nil when the user chose rules only.
    private static func shortReason(for error: Error) -> String? {
        switch error {
        case ClassificationError.unknownFolder:
            return error.localizedDescription
        case ClassificationError.parseError:
            return "LLM answer was not usable"
        default:
            let message = error.localizedDescription
            return message == FailingLLMService.rulesOnlyMessage ? nil : "LLM failed (\(message))"
        }
    }
    
    /// Batch classify multiple files. `items` are their names in the debug log.
    func classifyFiles(_ files: [FileMetadata], items: [String] = []) async -> [ClassificationResult] {
        await withTaskGroup(of: (Int, ClassificationResult).self) { group in
            for (index, file) in files.enumerated() {
                group.addTask {
                    let result = await DebugLog.$item.withValue(items.indices.contains(index) ? items[index] : nil) {
                        await self.classifyFile(file)
                    }
                    return (index, result)
                }
            }
            
            var results: [(Int, ClassificationResult)] = []
            for await result in group {
                results.append(result)
            }
            
            // Sort by original index to maintain order
            return results.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }
    
    // MARK: - Private Methods
    
    private func classifyWithLLM(metadata: FileMetadata, preCategory: String?) async throws -> ClassificationResult {
        // Build the prompt
        let prompt = promptBuilder.buildPrompt(metadata: metadata, preCategory: preCategory)
        
        #if DEBUG
        if let contentPreview = metadata.contentPreview, !contentPreview.isEmpty {
            print("📄 Content preview available (\(contentPreview.count) chars) for: \(metadata.fileName)")
        } else {
            print("⚠️ No content preview for: \(metadata.fileName) (extension: .\(metadata.fileExtension))")
        }
        #endif
        
        // Call LLM service
        DebugLog.shared.write("asking the AI, prompt of \(prompt.count) characters")
        let response = try await llmService.generateCompletion(prompt: prompt)
        
        // Parse and validate response
        guard let result = parseClassificationResponse(response) else {
            throw ClassificationError.parseError("Failed to parse LLM response: \(response)")
        }
        
        // Fix-up rules must not undo an answer the LLM took from the user's own corrections.
        let followsCorrection = promptBuilder.pastAnswers.examples(for: metadata).contains {
            $0.kind == .correction && $0.correctCategory == result.category && $0.correctSubfolder == result.subfolder
        }
        let normalized = followsCorrection ? result : ClassificationConstants.normalizeLLMClassification(
            result,
            metadata: metadata
        )
        if normalized.category != result.category || normalized.subfolder != result.subfolder {
            let known = ClassificationSchema.allows(category: result.category, subfolder: result.subfolder)
            DebugLog.shared.write("a rule changed the answer from \(known ? "\(result.category)/\(result.subfolder)" : "an unknown folder")")
            print("↪️ \(metadata.fileName): corrected \(result.category)/\(result.subfolder) → \(normalized.category)/\(normalized.subfolder)")
        }

        guard ClassificationSchema.allows(category: normalized.category, subfolder: normalized.subfolder) else {
            throw ClassificationError.unknownFolder("\(normalized.category)/\(normalized.subfolder)")
        }
        guard validateClassificationResult(normalized) else {
            throw ClassificationError.parseError("Validation failed for result: \(normalized)")
        }

        guard UntrustedText.givesOrders(metadata) else { return normalized }
        DebugLog.shared.write("the file reads like orders to an AI, so confidence is limited")
        return ClassificationResult(
            category: normalized.category, subfolder: normalized.subfolder,
            confidence: min(normalized.confidence, Self.confidenceForOrders),
            reasoning: "Check this one: the file reads as if it gives orders to an AI"
                + (normalized.reasoning.map { "; \($0)" } ?? ""),
            method: normalized.method
        )
    }
    
    /// Parse LLM response with robust error handling
    private func parseClassificationResponse(_ response: String) -> ClassificationResult? {
        // Clean the response - remove markdown code blocks if present
        var cleanedResponse = response.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove markdown code blocks
        if cleanedResponse.hasPrefix("```") {
            cleanedResponse = cleanedResponse.replacingOccurrences(of: "```json", with: "")
            cleanedResponse = cleanedResponse.replacingOccurrences(of: "```", with: "")
            cleanedResponse = cleanedResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        // Try to find JSON object if there's extra text
        if let jsonStart = cleanedResponse.firstIndex(of: "{"),
           let jsonEnd = cleanedResponse.lastIndex(of: "}") {
            cleanedResponse = String(cleanedResponse[jsonStart...jsonEnd])
        }
        
        // Parse JSON
        guard let data = cleanedResponse.data(using: .utf8) else {
            print("⚠️ Failed to convert response to data")
            return nil
        }
        
        do {
            let decoder = JSONDecoder()
            var result = try decoder.decode(ClassificationResult.self, from: data)
            result.method = .llm
            // Ensure reasoning is not nil
            if result.reasoning == nil {
                result = ClassificationResult(
                    category: result.category,
                    subfolder: result.subfolder,
                    confidence: result.confidence,
                    reasoning: "LLM classification",
                    method: .llm
                )
            }
            return result
        } catch {
            print("⚠️ JSON parsing error: \(error)")
            print("Response was: \(cleanedResponse)")
            return nil
        }
    }
    
    /// Validate classification result
    private func validateClassificationResult(_ result: ClassificationResult) -> Bool {
        guard ClassificationConstants.personalDomainCategories.contains(result.category) else {
            print("⚠️ Invalid category: \(result.category)")
            return false
        }

        let validSubfolders = ClassificationConstants.personalDomainSubfolders[result.category] ?? []
        guard validSubfolders.contains(result.subfolder) else {
            print("⚠️ Invalid subfolder '\(result.subfolder)' for category '\(result.category)'")
            return false
        }
        
        // Check confidence is in valid range
        guard (0.0...1.0).contains(result.confidence) else {
            print("⚠️ Invalid confidence: \(result.confidence)")
            return false
        }
        
        // Check subfolder doesn't contain invalid characters
        guard !result.subfolder.contains("/") && !result.subfolder.contains("\\") else {
            print("⚠️ Subfolder contains invalid path separators")
            return false
        }
        
        return true
    }
}

// MARK: - Classification Error
// Note: ClassificationError is defined in ClassificationResult.swift

// MARK: - Classification Method

enum ClassificationMethod: String, Codable, Equatable {
    case llm = "llm"
    case fallback = "fallback"
    case hybrid = "hybrid"
    /// Chosen by the user in the dry run.
    case user = "user"
    /// Already in a Category/Subfolder folder, so nobody was asked.
    case filed = "filed"
}