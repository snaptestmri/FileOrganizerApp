import XCTest
@testable import FileOrganizerApp

final class FolderDestinationTests: XCTestCase {

    func testPersonComesFromFileNamesOnlyWhenMostAgree() {
        let jon = KnownPerson(displayName: "Jon Paul", matchTokens: ["jon_paul"])
        let result = ClassificationResult(category: "Finance", subfolder: "Taxes", confidence: 0.9)
        func owner(_ files: [String]) -> DocumentOwnership {
            OrganizePlanner.planFolder(metadata: .folder(named: "Zorblat", preview: "about jon_paul"), looseFileNames: files,
                                       classification: result, profile: UserProfile(), knownPeople: [jon]).subject.ownership
        }
        XCTAssertEqual(owner(["jon_paul a", "jon_paul b"]), .other)
        XCTAssertEqual(owner(["jon_paul a", "b", "c"]), .unknown)
    }

    func testFolderNameSaysMoreThanItsFiles() {
        XCTAssertEqual(FileMetadata.folder(named: "Taxes 2023", preview: nil, intent: "payroll").detectedIntent, "tax")
        XCTAssertEqual(FileMetadata.folder(named: "Zorblat", preview: nil, intent: "payroll").detectedIntent, "payroll")
    }
}
