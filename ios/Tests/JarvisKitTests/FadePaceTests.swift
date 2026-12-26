import XCTest
@testable import JarvisKit

final class FadePaceTests: XCTestCase {
    /// Nothing shows before it has started, and it all ends solid.
    func testABatchFadesInFromNothing() {
        var pace = FadePace()
        pace.add(upTo: 10, now: 100)
        XCTAssertEqual(pace.opacity(0, at: 100), 0)
        XCTAssertEqual(pace.opacity(9, at: 100.1), 0, "the last hasn't started yet")
        XCTAssertGreaterThan(pace.opacity(0, at: 100.1), 0)
        XCTAssertLessThanOrEqual(pace.endsAt, 100 + FadePace.catchUp + FadePace.fade)
        for index in 0..<10 { XCTAssertEqual(pace.opacity(index, at: pace.endsAt + 0.001), 1) }
    }

    /// A new batch waits for the one before it to start, and never pops in.
    func testTheNextBatchFollowsOn() {
        var pace = FadePace()
        pace.add(upTo: 10, now: 100)
        pace.add(upTo: 30, now: 100.1)
        XCTAssertEqual(pace.opacity(10, at: 100.19), 0, "the first batch is still starting")
        for step in 0..<40 {
            let now = 100.1 + Double(step) * 0.01
            for index in 1..<30 {
                XCTAssertLessThanOrEqual(pace.opacity(index, at: now), pace.opacity(index - 1, at: now) + 0.0001, "in reading order")
            }
        }
        XCTAssertLessThanOrEqual(pace.endsAt, 100.1 + FadePace.catchUp + FadePace.fade + 0.001)
    }

    /// One long chunk after a short one still catches up, however long it is.
    func testALongChunkDoesNotFallBehind() {
        var pace = FadePace()
        pace.add(upTo: 2, now: 100)
        pace.add(upTo: 2000, now: 100.01)
        XCTAssertLessThanOrEqual(pace.endsAt, 100.01 + FadePace.catchUp + FadePace.fade + 0.001)
        // Even when both come at the very same moment.
        var together = FadePace()
        together.add(upTo: 2, now: 100)
        together.add(upTo: 2000, now: 100)
        XCTAssertLessThanOrEqual(together.endsAt, 100 + 2 * FadePace.catchUp + FadePace.fade)
    }

    /// After a pause, the earlier words stay solid and the new ones fade.
    func testAfterAPause() {
        var pace = FadePace()
        pace.add(upTo: 10, now: 100)
        pace.add(upTo: 20, now: 105)
        XCTAssertEqual(pace.opacity(9, at: 105), 1)
        XCTAssertEqual(pace.opacity(10, at: 105), 0)
        // Text that got shorter (closing markdown) schedules nothing new.
        let before = pace
        pace.add(upTo: 18, now: 105.1)
        XCTAssertEqual(pace.length, before.length)
        XCTAssertEqual(pace.endsAt, before.endsAt)
    }
}
