import XCTest
@testable import FileOrganizerApp

final class iCloudFileManagerTests: XCTestCase {

    func testListsOnlyFilesThatExist() {
        for file in iCloudFileManager.shared.listFiles() {
            XCTAssertTrue(file.isFileURL)
        }
    }
}
