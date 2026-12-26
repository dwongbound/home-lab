// Date formatters made once and reused (speed pass, 2026-12-25). Building a
// DateFormatter costs far more than using one, and chat rows, notice rows
// and the orb's callouts each built a new one on every redraw.
import Foundation

public enum Formatters {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: DateFormatter] = [:]

    /// A formatter for this pattern, locale and time zone. DateFormatter is
    /// safe to use from any thread once set up; only the table is locked.
    public static func date(_ pattern: String, locale: String = "en_US_POSIX", zone: TimeZone) -> DateFormatter {
        let key = "\(pattern)|\(locale)|\(zone.identifier)|\(zone.secondsFromGMT())"
        lock.lock()
        defer { lock.unlock() }
        if let hit = made[key] { return hit }
        let format = DateFormatter()
        format.locale = Locale(identifier: locale)
        format.timeZone = zone
        format.dateFormat = pattern
        made[key] = format
        return format
    }
}
