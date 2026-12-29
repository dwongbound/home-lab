// More Health for Jarvis (Dylan, 2026-12-21: "Do 2, 3, and 4"): per day
// steps, active energy, resting heart rate, HRV and weight, plus workouts,
// read from Apple Health on the iPhone and sent each day and when they
// change, like sleep. Pure here; App/HealthSync.swift reads Health.
//
// Never logs, prints or reports a health value.
import Foundation

/// One Health day (midnight to midnight, the way Jarvis keys them; he
/// applies the 6 AM rule himself) of numbers; nil = nothing in Health.
public struct HealthDay: Codable, Equatable, Sendable {
    /// YYYY-MM-DD.
    public let date: String
    public var steps: Int?
    public var activeKcal: Int?
    /// Beats a minute.
    public var restingHr: Int?
    /// Milliseconds (SDNN, as Health keeps it).
    public var hrvMs: Double?
    /// The day's last weigh-in.
    public var weightKg: Double?

    public init(date: String, steps: Int? = nil, activeKcal: Int? = nil, restingHr: Int? = nil, hrvMs: Double? = nil, weightKg: Double? = nil) {
        self.date = date
        self.steps = steps
        self.activeKcal = activeKcal
        self.restingHr = restingHr
        self.hrvMs = hrvMs
        self.weightKg = weightKg
    }

    /// Nothing at all that day.
    public var isEmpty: Bool {
        steps == nil && activeKcal == nil && restingHr == nil && hrvMs == nil && weightKg == nil
    }

    var json: [String: Any] {
        var out: [String: Any] = ["date": date]
        if let steps { out["steps"] = steps }
        if let activeKcal { out["active_kcal"] = activeKcal }
        if let restingHr { out["resting_hr"] = restingHr }
        if let hrvMs { out["hrv_ms"] = (hrvMs * 10).rounded() / 10 }
        if let weightKg { out["weight_kg"] = (weightKg * 10).rounded() / 10 }
        return out
    }
}

/// One workout.
public struct HealthWorkout: Codable, Equatable, Sendable {
    /// Health's own id, so a resend replaces it.
    public let id: String
    /// "running", "walking", "cycling", "volleyball"…
    public let type: String
    public let start: String
    public let end: String
    public let minutes: Int
    public let kcal: Int?
    public let distanceM: Int?

    public init(id: String, type: String, start: Date, end: Date, kcal: Double?, distanceM: Double?) {
        self.id = id
        self.type = type
        self.start = LocationFix.stamp(start)
        self.end = LocationFix.stamp(end)
        self.minutes = max(0, Int((end.timeIntervalSince(start) / 60).rounded()))
        self.kcal = kcal.map { Int($0.rounded()) }
        self.distanceM = distanceM.map { Int($0.rounded()) }
    }

    var json: [String: Any] {
        var out: [String: Any] = ["id": id, "type": type, "start": start, "end": end, "minutes": minutes]
        if let kcal { out["kcal"] = kcal }
        if let distanceM { out["distance_m"] = distanceM }
        return out
    }
}

public enum HealthDaily {
    /// How many days each send covers (today and the 6 before), so a late
    /// watch sync still lands.
    public static let days = 7

    /// Midnight starting the oldest day sent.
    public static func firstDay(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
    }

    /// The days sent as YYYY-MM-DD, oldest first, ending today on the clock.
    public static func keys(now: Date = Date(), calendar: Calendar = .current) -> [String] {
        let first = firstDay(now: now, calendar: calendar)
        return (0..<days).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: first).map { ActivityDay.key($0, calendar: calendar) }
        }
    }

    /// The body for POST /api/jarvis/health/daily; nil when there's nothing.
    public static func body(days: [HealthDay], workouts: [HealthWorkout]) -> [String: Any]? {
        let kept = days.filter { !$0.isEmpty }
        if kept.isEmpty && workouts.isEmpty { return nil }
        return ["days": kept.map(\.json), "workouts": workouts.map(\.json)]
    }

    /// A fingerprint of what was sent, so the same numbers aren't sent again.
    public static func fingerprint(days: [HealthDay], workouts: [HealthWorkout]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(Pair(days: days, workouts: workouts))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private struct Pair: Encodable {
        let days: [HealthDay]
        let workouts: [HealthWorkout]
    }
}
