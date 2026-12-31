import XCTest
@testable import FileOrganizerApp

/// Reading a file for the AI takes little time, memory and disk, however large the file is.
final class ReadingLimitsTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("Reading-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(at: dir) }

    private func preview(_ name: String, _ data: Data) throws -> String? {
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return FileMetadata.extract(from: url, includePreview: true, maxPreviewLength: 500)?.contentPreview
    }

    func testLargeTextFileIsNotReadWhole() throws {
        let url = dir.appendingPathComponent("big.log")
        try Data("hello ".utf8).write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 400 << 20)   // sparse: takes no disk space
        try handle.close()
        var before = rusage(), after = rusage()
        getrusage(RUSAGE_SELF, &before)
        let text = FileMetadata.extract(from: url, includePreview: true, maxPreviewLength: 500)?.contentPreview
        getrusage(RUSAGE_SELF, &after)
        XCTAssertEqual(text?.hasPrefix("hello"), true)
        XCTAssertLessThan(after.ru_maxrss - before.ru_maxrss, 100 << 20)
    }

    /// The cut can fall inside a character of several bytes, at any offset.
    func testCutInsideACharacterKeepsTheText() throws {
        for shift in 0..<4 {
            let text = String(repeating: "x", count: shift) + String(repeating: "😀", count: 100_000)
            XCTAssertEqual(try preview("emoji.txt", Data(text.utf8)), String(text.prefix(500)), "shift \(shift)")
        }
    }

    func testOtherEncodings() throws {
        let text = "Résumé für Zoë"
        XCTAssertEqual(try preview("utf16.txt", XCTUnwrap(text.data(using: .utf16))), text)
        XCTAssertEqual(try preview("mac.txt", XCTUnwrap(text.data(using: .macOSRoman))), text)
        XCTAssertNil(try preview("empty.txt", Data()))
    }

    private func docx(_ name: String, xml: String, padding: Int = 0) throws -> URL {
        let folder = dir.appendingPathComponent("src-\(UUID().uuidString)")
        try fm.createDirectory(at: folder.appendingPathComponent("word"), withIntermediateDirectories: true)
        try xml.write(to: folder.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        if padding > 0 { try Data(count: padding).write(to: folder.appendingPathComponent("word/media.bin")) }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = folder
        let url = dir.appendingPathComponent(name)
        zip.arguments = ["-qr", url.path, "."]
        try zip.run()
        zip.waitUntilExit()
        return url
    }

    func testWordTextIsRead() throws {
        let url = try docx("Letter [1].docx", xml: "<w:t>Dear</w:t><w:t xml:space=\"preserve\">Tom &amp; Ann</w:t>", padding: 50 << 20)
        XCTAssertEqual(FileMetadata.extract(from: url, includePreview: true, maxPreviewLength: 500)?.contentPreview, "Dear Tom & Ann ")
    }

    /// 100 MB of XML in a file of about 100 KB.
    func testWordFileThatUnpacksToALotIsCutOff() throws {
        let url = try docx("bomb.docx", xml: "<w:t>start</w:t>" + String(repeating: "a", count: 100 << 20))
        let start = Date()
        var before = rusage(), after = rusage()
        getrusage(RUSAGE_SELF, &before)
        XCTAssertEqual(FileMetadata.extract(from: url, includePreview: true, maxPreviewLength: 500)?.contentPreview, "start ")
        getrusage(RUSAGE_SELF, &after)
        XCTAssertLessThan(after.ru_maxrss - before.ru_maxrss, 100 << 20)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    func testDownloadAddressIsReadFromTheFile() throws {
        let url = dir.appendingPathComponent("form.bin")
        try Data([1]).write(to: url)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["https://irs.gov/f1040.pdf", "https://irs.gov"], format: .binary, options: 0)
        let status = plist.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, plist.count, 0, 0) }
        XCTAssertEqual(status, 0)
        XCTAssertEqual(FileMetadata.extract(from: url)?.downloadSite, "irs.gov")
    }

    func testManySmallFilesAreQuick() throws {
        let urls = (0..<50).map { dir.appendingPathComponent("f\($0).bin") }
        for url in urls { try Data([1]).write(to: url) }
        let start = Date()
        for url in urls { XCTAssertNotNil(FileMetadata.extract(from: url, includePreview: true)) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
