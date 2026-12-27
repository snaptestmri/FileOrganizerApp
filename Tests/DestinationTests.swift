import XCTest
import Foundation
@testable import FileOrganizerApp

/// Region and person matching, and asking about new names before making a person folder.
final class DestinationTests: XCTestCase {

    private let alex = UserProfile(fullName: "Alex Morgan", homeRegion: "Oregon")

    private func resolve(_ name: String, profile: UserProfile? = nil, known: [KnownPerson] = []) -> SubjectResolution {
        SubjectResolver(profile: profile ?? alex, knownPeople: known)
            .resolve(FileMetadataTestFactory.make(fileName: name))
    }

    private func person(_ name: String, _ tokens: [String] = []) -> KnownPerson {
        KnownPerson(displayName: name, matchTokens: tokens)
    }

    // MARK: - Regions

    func testWordsThatOnlyContainARegionAreIgnored() {
        for text in [
            "The company will pay you", "if you have any questions", "Bank of America statement",
            "Indianapolis, Indiana rental agreement", "Germany and Africa trip", "ca va, ny tid",
            "Contact sales@example.co.uk", "New Jersey resident return",
        ] {
            XCTAssertNil(RegionCatalog.detectRegion(in: text), text)
        }
    }

    func testRealRegionSignalsAreFound() {
        for (text, slug) in [
            ("Ship to: Albany, NY 12207", "New-York"), ("Albany NY 12207-1234", "New-York"), ("Office (TX)", "Texas"),
            ("San Jose, CA", "California"), ("State of New York", "New-York"), ("new_york_lease.pdf", "New-York"),
            ("NYC-parking.pdf", "New-York"), ("PG&E bill", "California"), ("visa_India_2024.pdf", "India"),
            ("AadhaarCard.pdf", "India"), ("UK visa", "United-Kingdom"), ("Leeds, England", "United-Kingdom"),
        ] {
            XCTAssertEqual(RegionCatalog.detectRegion(in: text)?.slug, slug, text)
        }
    }

    // MARK: - People

    func testKnownPeopleMatchOnWholeNames() {
        let known = [person("Ann Lee", ["ann"]), person("Jamie Morgan")]
        for name in ["Ann-invoice.pdf", "AnnLee.pdf", "ann_2024.pdf"] {
            XCTAssertEqual(resolve(name, known: known).subjectSlug, "Ann Lee", name)
        }
        for name in ["MORGAN, JAMIE - W2.pdf", "Jamie_Morgan_offer.pdf", "JamieMorgan.pdf"] {
            XCTAssertEqual(resolve(name, known: known).subjectSlug, "Jamie Morgan", name)
        }
        XCTAssertNotEqual(resolve("annual report.pdf", known: known).ownership, .other)
    }

    func testNewNameIsAskedAboutAndNeverFiled() {
        let jamie = resolve("MORGAN, JAMIE - W2.pdf")
        XCTAssertNotEqual(jamie.ownership, .other)
        XCTAssertEqual(jamie.suggestedName, "Jamie Morgan", "a shared surname does not make it the user's")
        XCTAssertEqual(resolve("SMITH, ALEX.pdf").suggestedName, "Alex Smith", "nor does a shared first name")
        XCTAssertEqual(resolve("RICHARDSON, MARY.pdf", known: [person("Jon Richardson", ["richardson"])]).suggestedName,
                       "Mary Richardson")
    }

    func testUsersOwnNameAndNonNamesAreNotAskedAbout() {
        XCTAssertEqual(resolve("MORGAN, ALEX - W2.pdf").ownership, .mine)
        for name in ["MORGAN, ALEX - W2.pdf", "Taxes, Federal.pdf", "my_real_estate_taxes.pdf", "real_estate_listing.pdf"] {
            XCTAssertNil(resolve(name).suggestedName, name)
        }
    }

    func testRuledOutNamesAndDisabledPersonFoldersAreNotAskedAbout() {
        var ruledOut = alex
        ruledOut.notOtherPeople = ["Massachusetts Boston"]
        XCTAssertNotNil(resolve("Boston, Massachusetts.pdf").suggestedName)
        XCTAssertNil(resolve("Boston, Massachusetts.pdf", profile: ruledOut).suggestedName)
        var off = alex
        off.enableSubjectFolders = false
        XCTAssertNil(resolve("MORGAN, JAMIE.pdf", profile: off).suggestedName)
    }

    func testProfileSavedBeforeRuledOutNamesStillLoads() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(alex)) as? [String: Any])
        object.removeValue(forKey: "notOtherPeople")
        let loaded = try JSONDecoder().decode(UserProfile.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(loaded.fullName, "Alex Morgan")
    }

    // MARK: - Dry run

    func testFileWithANewNameIsHeldUntilAnswered() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("DestinationTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try "x".write(to: root.appendingPathComponent("MORGAN, JAMIE - resume.pdf"), atomically: true, encoding: .utf8)

        let manager = FileClassificationManager(llmService: FailingLLMService())
        manager.enableTelemetry = false
        let mover = AIClassifierMover(sourceFolder: root, classificationManager: manager, profile: alex)
        var files = try await mover.classifyAll()

        // Agreeing with the folder does not answer whose file it is.
        files[0] = mover.confirming(files[0])
        let asked = mover.buildPlan(from: files)
        XCTAssertEqual(asked.report.rows[0].action, .needsPerson)
        XCTAssertEqual(asked.report.rows[0].suggestedName, "Jamie Morgan")
        XCTAssertEqual(asked.report.reviewCount, 1)
        XCTAssertTrue(asked.plan.isEmpty)

        let folder = files[0].classification.destinationPath
        let yes = mover.updatingPeople(in: files, profile: alex, knownPeople: [person("Jamie Morgan")])
        XCTAssertTrue(yes[0].confirmed)
        let yesRow = mover.buildPlan(from: yes).report.rows[0]
        XCTAssertEqual(yesRow.action, .move)
        XCTAssertEqual(yesRow.proposedLocation, "Others/Jamie Morgan/\(folder)")

        var ruledOut = alex
        ruledOut.notOtherPeople = ["Jamie Morgan"]
        let no = mover.updatingPeople(in: files, profile: ruledOut, knownPeople: [])
        let noRow = mover.buildPlan(from: no).report.rows[0]
        XCTAssertEqual(noRow.action, .move)
        XCTAssertEqual(noRow.proposedLocation, folder)
    }
}
