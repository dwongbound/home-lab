// Which day a moment's stats belong to (Dylan, 2026-12-05: "dont rollover a
// days stats … until 6 am … and count 12-6am as part of the previous day").
// Food, activity and usage all use it, the same rule Jarvis uses for the
// numbers he sends; the calendar, "Next up" and chat times stay on the clock.
import Foundation

public enum StatDay {
    /// The hour a new stats day starts.
    public static let rolloverHour = 6

    /// The calendar day (its midnight) that `date`'s stats count toward:
    /// before 6 AM, the day before.
    public static func day(_ date: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: date)
        guard calendar.component(.hour, from: date) < rolloverHour else { return midnight }
        return calendar.date(byAdding: .day, value: -1, to: midnight) ?? midnight
    }

    /// When stats day `day` starts: 6 AM on that calendar day.
    public static func start(of day: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: rolloverHour, minute: 0, second: 0, of: calendar.startOfDay(for: day)) ?? day
    }

    /// When the stats day holding `now` began (6 AM today, or yesterday before 6 AM).
    public static func todayStart(now: Date = Date(), calendar: Calendar = .current) -> Date {
        start(of: day(now, calendar: calendar), calendar: calendar)
    }
}
