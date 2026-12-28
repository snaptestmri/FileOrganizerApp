import XCTest
@testable import FileOrganizerApp

/// What the prompt may hold. It goes to whichever service is selected, so there is one rule for all.
final class PromptPrivacyTests: XCTestCase {

    private func metadata(name: String = "report.pdf", text: String? = nil, whereFrom: String? = nil) -> FileMetadata {
        FileMetadata(
            fileName: name, fileExtension: "pdf", fileNameWithoutExtension: "report", fullPath: nil, parentFolder: "Downloads",
            fileSize: 1, fileSizeFormatted: "1 KB", creationDate: nil, modificationDate: nil, fileType: nil, mimeType: nil,
            isDirectory: false, isHidden: false, isPackage: false, contentPreview: text, hasTextContent: text != nil,
            siblingFiles: nil, folderDepth: 1, commonPatterns: [], isProjectDirectory: false, hasTemporalName: false,
            detectedIntent: nil, author: "Robin Example", keywords: ["budget"], whereFrom: whereFrom)
    }

    private func prompt(_ metadata: FileMetadata, people: [KnownPerson] = []) -> String {
        let builder = ClassificationPromptBuilder()
        builder.userProfile = UserProfile(fullName: "Alex Primary", homeRegion: "California")
        builder.knownPeople = people
        return builder.buildPrompt(metadata: metadata, preCategory: nil)
    }

    func testOnlyTheSiteOfADownloadIsSent() {
        let url = "https://user:pw@files.bank.example/u/8812/stmt.pdf?token=SECRET&sig=abc#part"
        let text = prompt(metadata(whereFrom: url))
        XCTAssertTrue(text.contains("Downloaded from: files.bank.example\n"))
        for part in ["SECRET", "8812", "stmt.pdf", "pw@", "https://user"] { XCTAssertFalse(text.contains(part), part) }
    }

    func testADownloadSourceThatIsNotAWebAddressIsLeftOut() {
        for source in ["Robin <robin@mail.example>", "file:///Users/robin/x.pdf", "message:%3Cabc@mail.example%3E", ""] {
            XCTAssertFalse(prompt(metadata(whereFrom: source)).contains("Downloaded from"), source)
        }
    }

    func testAuthorIsNotSentAndKeywordsAre() {
        let text = prompt(metadata())
        XCTAssertFalse(text.contains("Robin Example"))
        XCTAssertTrue(text.contains("Keywords: budget"))
    }

    func testKnownPeopleAreNamedOnlyForFilesThatMentionThem() {
        let people = [KnownPerson(displayName: "Jamie Morgan", matchTokens: ["Jamie Morgan", "jmorgan"]),
                      KnownPerson(displayName: "Sam Rivers", matchTokens: ["Sam Rivers"])]
        let none = prompt(metadata(), people: people)
        XCTAssertFalse(none.contains("Jamie") || none.contains("Rivers") || none.contains("Known other people"))
        for file in [metadata(name: "jmorgan_1099.pdf"), metadata(text: "Patient: JAMIE MORGAN")] {
            let text = prompt(file, people: people)
            XCTAssertTrue(text.contains("• Jamie Morgan"))
            XCTAssertFalse(text.contains("Rivers"))
        }
    }

    func testExamplesNameNoRealPersonOrEmployer() {
        let text = prompt(metadata())
        for name in ["Mrinal", "Thigale", "Avaya"] { XCTAssertFalse(text.contains(name), name) }
    }
}
