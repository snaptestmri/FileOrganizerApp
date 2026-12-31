import XCTest
@testable import FileOrganizerApp

final class CSVTests: XCTestCase {
    func testFormulasBecomePlainText() {
        XCTAssertEqual(CSV.escape("=1+1.pdf"), "'=1+1.pdf")
        XCTAssertEqual(CSV.escape("+a"), "'+a")
        XCTAssertEqual(CSV.escape("-a"), "'-a")
        XCTAssertEqual(CSV.escape("@SUM(A1)"), "'@SUM(A1)")
        XCTAssertEqual(CSV.escape("\t=1"), "'\t=1")
        XCTAssertEqual(CSV.escape(#"=HYPERLINK("http://x","y")"#), #""'=HYPERLINK(""http://x"",""y"")""#)
    }

    func testOrdinaryValues() {
        XCTAssertEqual(CSV.line(["a=b.pdf", "0.95", "", "x, y", "say \"hi\"", "two\r\nlines"]),
                       "a=b.pdf,0.95,,\"x, y\",\"say \"\"hi\"\"\",\"two\r\nlines\"\n")
    }

    func testDryRunExportUsesIt() {
        let report = DryRunReport(sourceFolder: URL(fileURLWithPath: "/tmp"), createdAt: Date(), rows: [
            DryRunRow(fileName: "=cmd.txt", currentLocation: "", proposedLocation: "", proposedName: "=cmd.txt",
                      action: .leftInPlace, reason: nil, sourcePath: "/tmp/=cmd.txt", kind: .file, fileCount: 1, folderPaths: [])])
        XCTAssertTrue(report.csv().contains("\n'=cmd.txt,"))
    }
}
