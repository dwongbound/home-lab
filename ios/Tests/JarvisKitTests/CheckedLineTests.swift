// The "Checked calendar, forecast" line over a reply.
import XCTest
@testable import JarvisKit

final class CheckedLineTests: XCTestCase {
    func testOneLookup() {
        XCTAssertEqual(CheckedLine.settled(["weather"]), "Checked forecast")
        XCTAssertEqual(CheckedLine.settled(["web"]), "Searched the web")
        XCTAssertEqual(CheckedLine.settled(["files"]), "Searched files")
    }

    func testSeveralInOrderOnce() {
        XCTAssertEqual(CheckedLine.settled(["calendar", "weather", "calendar"]), "Checked calendar, forecast")
        XCTAssertEqual(CheckedLine.settled(["web", "page"]), "Searched the web")
        XCTAssertEqual(CheckedLine.settled(["read_email", "web", "email"]), "Checked email, web")
    }

    /// Actions and kinds this build doesn't know say nothing.
    func testUnknownKindsAreLeftOut() {
        XCTAssertNil(CheckedLine.settled([]))
        XCTAssertNil(CheckedLine.settled(["code", "something new"]))
        XCTAssertEqual(CheckedLine.settled(["code", "money"]), "Checked accounts")
    }

    func testTheLiveLabelLosesItsFullStop() {
        XCTAssertEqual(CheckedLine.live(" Let me check your calendar. "), "Let me check your calendar")
    }

    /// The kind rides beside the label; an older Jarvis sends none.
    func testTheKindIsReadFromTheStream() {
        XCTAssertEqual(ChatEvent.parse(line: #"{"type":"working","label":"One sec.","kind":"calendar"}"#), .working("One sec.", kind: "calendar"))
        XCTAssertEqual(ChatEvent.parse(line: #"{"type":"working","label":"One sec.","kind":null}"#), .working("One sec."))
    }
}
