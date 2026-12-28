import Foundation

struct FileMoveResults {
    let processedFiles: Int
    let movedFiles: Int
    let skippedFiles: Int
    let errorFiles: Int
    let timeTaken: String
    /// Files left in place because an identical copy is already at the destination.
    var duplicateFiles: Int = 0
}
