import XCTest
@testable import JarvisKit

final class StatDayTests: XCTestCase {
    private var la: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        la.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// 5:59 AM still counts as yesterday; 6:00 AM starts today.
    func testSixAMEdge() {
        XCTAssertEqual(StatDay.day(at(2026, 12, 5, 5, 59), calendar: la), la.startOfDay(for: at(2026, 12, 4, 12, 0)))
        XCTAssertEqual(StatDay.day(at(2026, 12, 5, 6, 0), calendar: la), la.startOfDay(for: at(2026, 12, 5, 12, 0)))
        XCTAssertEqual(StatDay.day(at(2026, 12, 5, 0, 30), calendar: la), la.startOfDay(for: at(2026, 12, 4, 12, 0)))
        XCTAssertEqual(StatDay.day(at(2026, 12, 5, 23, 59), calendar: la), la.startOfDay(for: at(2026, 12, 5, 12, 0)))
    }

    func testTodayStart() {
        XCTAssertEqual(StatDay.todayStart(now: at(2026, 12, 5, 3, 0), calendar: la), at(2026, 12, 4, 6, 0))
        XCTAssertEqual(StatDay.todayStart(now: at(2026, 12, 5, 9, 0), calendar: la), at(2026, 12, 5, 6, 0))
    }

    /// Food: the day string and "Today" follow the 6 AM day.
    func testDietToday() {
        XCTAssertEqual(Diet.statToday(at(2026, 12, 5, 2, 0)), "2026-12-04")
        XCTAssertEqual(Diet.statToday(at(2026, 12, 5, 7, 0)), "2026-12-05")
        XCTAssertEqual(Diet.title("2026-12-04", now: at(2026, 12, 5, 2, 0)), "Today")
        let food = Nutrition(date: "2026-12-04", eaten: 1200, goal: 2000, left: 800)
        XCTAssertTrue(food.isToday(now: at(2026, 12, 5, 4, 0)), "a 4 AM snack still sits on yesterday")
        XCTAssertFalse(food.isToday(now: at(2026, 12, 5, 6, 30)))
    }

    /// Activity: the day keys end on the stats day.
    func testActivityKeys() {
        XCTAssertEqual(ActivityDay.keys(count: 2, now: at(2026, 12, 5, 1, 0), calendar: la), ["2026-12-03", "2026-12-04"])
        XCTAssertEqual(ActivityDay.heading("2026-12-04", now: at(2026, 12, 5, 1, 0), calendar: la), "Today")
    }
}
