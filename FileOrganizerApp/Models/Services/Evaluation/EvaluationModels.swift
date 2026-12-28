//
//  EvaluationModels.swift
//  File Organizer App
//
//  Row-level and report types for classification evaluation.
//

import Foundation

// MARK: - Expected label

struct ExpectedLabel: Equatable, Codable {
    let expectedCategory: String
    let expectedSubfolder: String
}

/// A file description with the folder a person would choose for it.
struct LabelledFile {
    let metadata: FileMetadata
    let expected: ExpectedLabel
}

/// How the answers compare with the expected folders. Files without a label are not counted.
struct AccuracyScore: Equatable {
    let total: Int
    /// Same category and subfolder.
    let rightFolder: Int
    /// Same category, whatever the subfolder.
    let rightCategory: Int
    /// Wrong, and sure enough to be moved without review. The mistakes that matter most.
    let wronglyMoved: Int
    /// Would wait for the user, right or wrong.
    let held: Int

    var rightFolderShare: Double { Double(rightFolder) / Double(total) }
    var rightCategoryShare: Double { Double(rightCategory) / Double(total) }
}

// MARK: - Evaluation row

struct EvaluationRow: Equatable, Codable {
    let fileName: String
    let filePath: String
    let category: String
    let subfolder: String
    let confidence: Double
    let method: ClassificationMethod
    let durationMs: Double
    let reasoning: String?
    let error: String?
    let expected: ExpectedLabel?

    init(
        fileName: String,
        filePath: String,
        result: ClassificationResult,
        durationMs: Double,
        error: String? = nil,
        expected: ExpectedLabel? = nil
    ) {
        self.fileName = fileName
        self.filePath = filePath
        self.category = result.category
        self.subfolder = result.subfolder
        self.confidence = result.confidence
        self.method = result.method
        self.durationMs = durationMs
        self.reasoning = result.reasoning
        self.error = error
        self.expected = expected
    }

    var destinationPath: String {
        "\(category)/\(subfolder)"
    }

    /// Nil when the file has no label.
    var isRight: Bool? {
        expected.map { $0.expectedCategory == category && $0.expectedSubfolder == subfolder }
    }

    /// Whether the app would hold this answer for the user.
    var needsReview: Bool {
        ClassificationResult(category: category, subfolder: subfolder, confidence: confidence,
                             reasoning: reasoning, method: method).needsReview
    }
}

// MARK: - File set (discovery result)

struct EvaluationFileSet {
    let urls: [URL]
    let sourceDescription: String
    /// When non-nil, caller should delete this directory after the run (temporary fixtures).
    let cleanupDirectory: URL?
}

// MARK: - Evaluation report

struct EvaluationReport: Equatable, Codable {
    let config: EvaluationConfig
    let runLabel: String
    let sourceDescription: String
    let generatedAt: Date
    let rows: [EvaluationRow]

    // MARK: - Aggregates

    var fileCount: Int { rows.count }

    var successCount: Int {
        rows.filter { $0.error == nil }.count
    }

    var averageConfidence: Double {
        guard !rows.isEmpty else { return 0 }
        return rows.map(\.confidence).reduce(0, +) / Double(rows.count)
    }

    var averageDurationMs: Double {
        guard !rows.isEmpty else { return 0 }
        return rows.map(\.durationMs).reduce(0, +) / Double(rows.count)
    }

    var fallbackCount: Int {
        rows.filter { $0.method == .fallback }.count
    }

    var fallbackRate: Double {
        guard !rows.isEmpty else { return 0 }
        return Double(fallbackCount) / Double(rows.count)
    }

    var categoryDistribution: [String: Int] {
        var counts: [String: Int] = [:]
        for row in rows {
            counts[row.category, default: 0] += 1
        }
        return counts
    }

    var subfolderDistribution: [String: Int] {
        var counts: [String: Int] = [:]
        for row in rows {
            let key = "\(row.category)/\(row.subfolder)"
            counts[key, default: 0] += 1
        }
        return counts
    }

    /// Nil when no file has a label.
    var accuracy: AccuracyScore? {
        let labelled = rows.filter { $0.expected != nil }
        guard !labelled.isEmpty else { return nil }
        return AccuracyScore(
            total: labelled.count,
            rightFolder: labelled.filter { $0.isRight == true }.count,
            rightCategory: labelled.filter { $0.expected?.expectedCategory == $0.category }.count,
            wronglyMoved: labelled.filter { $0.isRight == false && !$0.needsReview }.count,
            held: labelled.filter(\.needsReview).count
        )
    }

    /// The score, then every wrong answer.
    func printAccuracy() {
        guard let score = accuracy else { return }
        print("ACCURACY \(runLabel) (\(config.model)), \(score.total) labelled files")
        print("  Right folder:   \(score.rightFolder) (\(String(format: "%.0f%%", score.rightFolderShare * 100)))")
        print("  Right category: \(score.rightCategory) (\(String(format: "%.0f%%", score.rightCategoryShare * 100)))")
        print("  Wrong and would be moved without review: \(score.wronglyMoved)")
        print("  Held for review: \(score.held)")
        for row in rows where row.isRight == false {
            let wanted = row.expected.map { "\($0.expectedCategory)/\($0.expectedSubfolder)" } ?? ""
            print("  WRONG \(row.fileName): \(row.destinationPath) (\(String(format: "%.2f", row.confidence))\(row.needsReview ? ", held" : "")), expected \(wanted)")
        }
    }

    // MARK: - Export

    func exportJSON(prettyPrinted: Bool = true) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        return try? encoder.encode(self)
    }

    static func decodeJSON(_ data: Data) throws -> EvaluationReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(EvaluationReport.self, from: data)
    }

    func exportCSV() -> String {
        var lines: [String] = [
            "fileName,filePath,runLabel,category,subfolder,confidence,method,durationMs,reasoning,error,expectedCategory,expectedSubfolder"
        ]
        for row in rows {
            lines.append([
                csvEscape(row.fileName),
                csvEscape(row.filePath),
                csvEscape(runLabel),
                csvEscape(row.category),
                csvEscape(row.subfolder),
                String(format: "%.4f", row.confidence),
                csvEscape(row.method.rawValue),
                String(format: "%.1f", row.durationMs),
                csvEscape(row.reasoning ?? ""),
                csvEscape(row.error ?? ""),
                csvEscape(row.expected?.expectedCategory ?? ""),
                csvEscape(row.expected?.expectedSubfolder ?? "")
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func printReport(to output: ((String) -> Void)? = nil) {
        let write = output ?? { print($0) }
        let divider = String(repeating: "=", count: 60)
        let dash = String(repeating: "-", count: 60)

        write(divider)
        write("Classification Evaluation Report")
        write(divider)
        write("Run label:      \(runLabel)")
        write("Source:         \(sourceDescription)")
        write("Generated:      \(ISO8601DateFormatter().string(from: generatedAt))")
        write("Files:          \(fileCount) (\(successCount) succeeded)")
        write("")
        write("Average confidence: \(String(format: "%.1f%%", averageConfidence * 100))")
        write("Average time:       \(String(format: "%.0f", averageDurationMs))ms")
        write("Fallback rate:      \(String(format: "%.1f%%", fallbackRate * 100)) (\(fallbackCount)/\(fileCount))")
        write("")

        if !categoryDistribution.isEmpty {
            write("Category distribution:")
            for (category, count) in categoryDistribution.sorted(by: { $0.key < $1.key }) {
                write("  \(category): \(count)")
            }
            write("")
        }

        write(dash)
        write("Per file:")
        for row in rows {
            write("  \(row.fileName)")
            if let error = row.error {
                write("    ERROR: \(error)")
            } else {
                write("    → \(row.destinationPath)")
                write("    Method: \(row.method.rawValue), Confidence: \(String(format: "%.2f", row.confidence)), Time: \(String(format: "%.0f", row.durationMs))ms")
                if let reasoning = row.reasoning {
                    write("    Reasoning: \(reasoning)")
                }
            }
        }
        write(divider)
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
