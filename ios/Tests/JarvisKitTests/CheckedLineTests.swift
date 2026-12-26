// The "Checked forecast, calendar" line over a reply.
import XCTest
@testable import JarvisKit

final class CheckedLineTests: XCTestCase {
    func testWhatHeLookedAtInOrderOnce() {
        XCTAssertEqual(CheckedLine.settled(["Checking the forecast.", "Looking at your calendar…", "Checking the Forecast."]), "Checked forecast, calendar")
        XCTAssertEqual(CheckedLine.settled(["Searching the web."]), "Checked web")
        XCTAssertEqual(CheckedLine.settled(["Looking up Gmail"]), "Checked Gmail")
    }

    /// Doing something isn't checking something.
    func testOnlyLookingCounts() {
        XCTAssertNil(CheckedLine.settled([]))
        XCTAssertNil(CheckedLine.settled(["Adding dinner to your calendar.", "Working on it", "Checking"]))
        XCTAssertNil(CheckedLine.settled(["Checking whether the 10:30 train still runs on a holiday"]))
        XCTAssertEqual(CheckedLine.settled(["Adding dinner.", "Reading your email."]), "Checked email")
    }

    func testManyAreCountedNotListed() {
        XCTAssertEqual(CheckedLine.settled(["Checking a1", "Checking b", "Checking c", "Checking d", "Checking e"]), "Checked a1, b, c +2")
    }

    func testTheLiveLabelLosesItsFullStop() {
        XCTAssertEqual(CheckedLine.live(" Searching the web. "), "Searching the web")
    }
}
