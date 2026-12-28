import XCTest
@testable import FileOrganizerApp

final class NumberedNameTests: XCTestCase {

    private func stem(_ name: String) -> String? { NumberedName(name)?.stem }

    func testMarkersAndYearsShareAStem() {
        XCTAssertEqual(stem("Course Week 1"), "course")
        XCTAssertEqual(stem("course week 02"), "course")
        XCTAssertEqual(stem("Taxes 2023"), stem("Taxes 2024"))
        XCTAssertEqual(stem("Smith (Part 1)"), "smith")
        XCTAssertNotEqual(stem("Smith Part 1"), stem("Jones Part 2"))
    }

    func testBareNames() {
        XCTAssertEqual(NumberedName("Disc 1")?.isBare, true)
        XCTAssertEqual(NumberedName("2023")?.isBare, true)
        XCTAssertEqual(NumberedName("Taxes 2023")?.isBare, false)
    }

    func testNamesWithoutATrailingNumber() {
        XCTAssertNil(NumberedName("Photos"))
        XCTAssertNil(NumberedName("2023 Taxes"))
        XCTAssertNil(NumberedName(""))
    }
}
