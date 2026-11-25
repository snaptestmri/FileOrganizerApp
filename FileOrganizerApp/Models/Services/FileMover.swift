import Foundation
import AppKit

struct FileMover {
    let sourceFolder: URL
    let baseTargetFolder: URL

    init(sourceFolder: URL) {
        self.sourceFolder = sourceFolder
        self.baseTargetFolder = sourceFolder
    }

    /// Organize without progress reporting. Same rules as `runWithProgress`.
    func run(with keywords: [KeywordEntry]) {
        _ = try? runWithProgress(with: keywords) { _, _, _ in }
    }

    func runWithProgress(with keywords: [KeywordEntry], progressCallback: @escaping (Int, Int, String) -> Void) throws -> FileMoveResults {
        let startTime = Date()
        let fm = FileManager.default

        // Skips hidden items, .app bundles and code-project folders.
        let files = FileScanning.organizableFiles(in: sourceFolder)

        func match(_ file: URL) -> KeywordEntry? {
            let lowerName = file.lastPathComponent.lowercased()
            return keywords.first { lowerName.contains($0.keyword.lowercased()) }
        }
        let totalFiles = files.filter { match($0) != nil }.count
        var processedFiles = 0
        var movedFiles = 0
        var skippedFiles = 0
        var errorFiles = 0
        var duplicateFiles = 0

        for file in files {
            let currentFileName = file.lastPathComponent
            guard let matchedKeyword = match(file) else {
                skippedFiles += 1
                continue
            }
            processedFiles += 1
            progressCallback(processedFiles, totalFiles, currentFileName)

            let targetFolder = baseTargetFolder
                .appendingPathComponent(matchedKeyword.category)
                .appendingPathComponent(matchedKeyword.subfolder)

            // Already filed by an earlier run: leave it alone instead of moving it onto itself.
            if FileScanning.isSameFolder(file.deletingLastPathComponent(), targetFolder) {
                skippedFiles += 1
                continue
            }

            let destination: URL
            switch FileScanning.placement(of: file, in: targetFolder) {
            case .identicalExists:
                duplicateFiles += 1
                continue
            case .moveTo(let url):
                destination = url
            }

            do {
                try fm.createDirectory(at: targetFolder, withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: destination)
                movedFiles += 1
                FileScanning.removeEmptyFolders(from: file.deletingLastPathComponent(), upTo: sourceFolder)
            } catch {
                errorFiles += 1
                FileScanning.removeEmptyFolders(from: targetFolder, upTo: sourceFolder)
                print("Error processing file \(currentFileName): \(error.localizedDescription)")
            }
        }

        return FileMoveResults(
            processedFiles: processedFiles,
            movedFiles: movedFiles,
            skippedFiles: skippedFiles,
            errorFiles: errorFiles,
            timeTaken: formatTimeInterval(Date().timeIntervalSince(startTime)),
            duplicateFiles: duplicateFiles
        )
    }

    static func chooseSourceFolder() -> URL? {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.allowsMultipleSelection = false
        return dialog.runModal() == .OK ? dialog.url : nil
    }
    
    private func formatTimeInterval(_ interval: TimeInterval) -> String {
        if interval < 1 {
            return String(format: "%.0f ms", interval * 1000)
        } else if interval < 60 {
            return String(format: "%.1f seconds", interval)
        } else {
            let minutes = Int(interval) / 60
            let seconds = Int(interval) % 60
            return "\(minutes)m \(seconds)s"
        }
    }
}
