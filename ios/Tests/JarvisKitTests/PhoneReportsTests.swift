import XCTest
@testable import JarvisKit

/// Ask Jarvis, Focus and battery, Health to Jarvis, and Reply (Dylan, 2026-12-21).
final class PhoneReportsTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_798_000_000)

    func testAskAnswerFoldsTheStream() {
        var answer = AskAnswer()
        XCTAssertFalse(answer.add(.turn(4)))
        answer.add(.delta("It's "))
        answer.add(.delta("62°."))
        XCTAssertTrue(answer.add(.done))
        XCTAssertEqual(answer.spoken, "It's 62°.")

        var approval = AskAnswer()
        XCTAssertTrue(approval.add(.approval(Approval(id: "a", tool: "t", summary: "s", expires: ""))))
        XCTAssertTrue(approval.spoken.contains("OK"))

        var failed = AskAnswer()
        failed.add(.error("Jarvis is restarting."))
        XCTAssertEqual(failed.spoken, "Jarvis is restarting.")
        XCTAssertFalse(AskAnswer().spoken.isEmpty)
    }

    func testBatteryChangesWorthSending() {
        let now = BatteryReading(level: 47, charging: false)
        XCTAssertTrue(now.differs(from: nil))
        XCTAssertFalse(now.differs(from: BatteryReading(level: 44, charging: false)), "same 10 % step")
        XCTAssertTrue(now.differs(from: BatteryReading(level: 51, charging: false)))
        XCTAssertTrue(now.differs(from: BatteryReading(level: 47, charging: true)), "unplugged")
        XCTAssertNil(BatteryReading.from(level: -1, charging: false))
        XCTAssertEqual(BatteryReading.from(level: 0.5, charging: true)?.level, 50)
    }

    func testDeviceBody() {
        XCTAssertNil(DeviceReport.body(focus: nil, battery: nil, at: noon))
        let body = DeviceReport.body(focus: FocusReading(on: true, name: " Sleep "), battery: BatteryReading(level: 80, charging: true), at: noon)
        let focus = body?["focus"] as? [String: Any]
        XCTAssertEqual(focus?["on"] as? Bool, true)
        XCTAssertEqual(focus?["name"] as? String, "Sleep")
        XCTAssertEqual((body?["battery"] as? [String: Any])?["level"] as? Int, 80)
        XCTAssertNil(FocusReading(on: false, name: "").name)
    }

    func testHealthBody() {
        let empty = HealthDay(date: "2026-12-20")
        let day = HealthDay(date: "2026-12-21", steps: 8000, activeKcal: 420, restingHr: 55, hrvMs: 61.23, weightKg: 70.04)
        let run = HealthWorkout(id: "w1", type: "running", start: noon, end: noon.addingTimeInterval(1800), kcal: 300.4, distanceM: 5012.6)
        XCTAssertNil(HealthDaily.body(days: [empty], workouts: []))
        let body = HealthDaily.body(days: [empty, day], workouts: [run])
        let days = body?["days"] as? [[String: Any]]
        XCTAssertEqual(days?.count, 1, "an empty day isn't sent")
        XCTAssertEqual(days?.first?["hrv_ms"] as? Double, 61.2)
        XCTAssertEqual(days?.first?["weight_kg"] as? Double, 70)
        let workout = (body?["workouts"] as? [[String: Any]])?.first
        XCTAssertEqual(workout?["minutes"] as? Int, 30)
        XCTAssertEqual(workout?["distance_m"] as? Int, 5013)
        XCTAssertEqual(HealthDaily.fingerprint(days: [day], workouts: [run]), HealthDaily.fingerprint(days: [day], workouts: [run]))
        XCTAssertNotEqual(HealthDaily.fingerprint(days: [day], workouts: []), HealthDaily.fingerprint(days: [day], workouts: [run]))
    }

    func testReplyFromTheLockScreen() {
        let payload: [AnyHashable: Any] = ["turn_id": 812, "notice_id": "n1"]
        let reply = PushTap(payload: payload, action: PushWords.replyAction, body: "Leave by 5:10", typed: "  ok thanks ")
        XCTAssertEqual(reply.replyToSend?.text, "ok thanks")
        XCTAssertEqual(reply.replyToSend?.replyTo, 812)
        XCTAssertEqual(reply.noticeToClear, "n1")
        XCTAssertEqual(reply.destination, .app, "a reply doesn't open the app")
        XCTAssertNil(PushTap(payload: payload, action: PushWords.replyAction, typed: "   ").replyToSend)
        XCTAssertNil(PushTap(payload: payload, action: "com.apple.UNNotificationDefaultActionIdentifier", typed: "x").replyToSend)
    }

    /// Health days are calendar days: 2 AM still counts as today.
    func testHealthDaysAreCalendarDays() {
        var la = Calendar(identifier: .gregorian)
        la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let twoAM = la.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 2))!
        let keys = HealthDaily.keys(now: twoAM, calendar: la)
        XCTAssertEqual(keys.count, 7)
        XCTAssertEqual(keys.last, "2026-12-21")
        XCTAssertEqual(keys.first, "2026-12-15")
        XCTAssertEqual(HealthDaily.firstDay(now: twoAM, calendar: la), la.date(from: DateComponents(year: 2026, month: 12, day: 15)))
    }
}
