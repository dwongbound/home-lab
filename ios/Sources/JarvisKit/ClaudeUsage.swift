// Jarvis's Claude use from snapshot `claudeUsage` (Jarvis GET /claude/usage):
// plan limits (session and weekly, read off his own calls) and tokens per
// day and per kind of work. Dollars cover background jobs only. Shown on the
// app's Claude screen (Dylan 2026-11-26: usage over money where there is one).
import Foundation

public struct ClaudeUsage: Decodable, Sendable, Equatable {
    /// One plan limit: how much of it is used and when it starts over.
    public struct Limit: Decodable, Sendable, Equatable, Identifiable {
        /// "session" or "weekly".
        public let name: String
        /// 0-100.
        public let usedPct: Int
        public let resetsAt: String?
        public var id: String { name }
    }

    /// One kind of work today ("chat", "talk", "nightly"…).
    public struct Kind: Decodable, Sendable, Equatable, Identifiable {
        public let kind: String
        public let usd: Double?
        public let calls: Int?
        public let tokens: Int?
        public var id: String { kind }
    }

    /// One of the last seven days, oldest first.
    public struct Day: Decodable, Sendable, Equatable, Identifiable {
        public let date: String
        public let usd: Double?
        public let tokens: Int?
        /// That day's use by kind of work; nil from an older Jarvis.
        public var kinds: [Kind]? = nil
        public var id: String { date }
    }

    /// Nil until Jarvis has seen his limits (just after a restart) or from an older Jarvis.
    public let limits: [Limit]?
    public let today: [Kind]
    public let days: [Day]
    /// Jarvis's daily background budget and what he's spent of it today.
    public let dailyUsd: Double?
    public let spentUsd: Double?

    enum CodingKeys: String, CodingKey { case limits, today, days, dailyUsd, spentUsd }

    /// Lists that won't decode read as empty, missing limits as nil.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        limits = (try? c.decodeIfPresent([Limit].self, forKey: .limits)) ?? nil
        today = ((try? c.decodeIfPresent([Kind].self, forKey: .today)) ?? nil) ?? []
        days = ((try? c.decodeIfPresent([Day].self, forKey: .days)) ?? nil) ?? []
        dailyUsd = (try? c.decodeIfPresent(Double.self, forKey: .dailyUsd)) ?? nil
        spentUsd = (try? c.decodeIfPresent(Double.self, forKey: .spentUsd)) ?? nil
    }

    /// The session limit, then the weekly one, whichever Jarvis sent.
    public var rings: [Limit] {
        let order = ["session", "weekly"]
        return (limits ?? []).filter { order.contains($0.name) }.sorted { order.firstIndex(of: $0.name)! < order.firstIndex(of: $1.name)! }
    }

    /// True when any day has a token count, so the bars show tokens; else dollars.
    public var hasTokens: Bool { days.contains { $0.tokens != nil } }

    /// Today's kinds, most tokens (or dollars) first.
    public var kindsByUse: [Kind] {
        today.sorted { ($0.tokens ?? 0, $0.usd ?? 0) > ($1.tokens ?? 0, $1.usd ?? 0) }
    }

    /// The kinds for the picked day, or the whole week when none is picked
    /// (Dylan, 2026-12-04: "i want the breakdown costs to change if i select
    /// a different day (and by default show whole week)"), most first. Falls
    /// back to today's kinds while Jarvis doesn't break days down; nil for a
    /// past day he hasn't broken down, so the screen can say so.
    public func kinds(on date: String?) -> [Kind]? {
        let broken = days.contains { !($0.kinds ?? []).isEmpty }
        let rows: [Kind]
        if let date {
            if let day = days.first(where: { $0.date == date }), let kinds = day.kinds, !kinds.isEmpty {
                rows = kinds
            } else if date == days.last?.date {
                rows = today
            } else {
                return nil
            }
        } else if broken {
            rows = Self.added(days.flatMap { $0.kinds ?? [] })
        } else {
            rows = today
        }
        return rows.sorted { ($0.tokens ?? 0, $0.usd ?? 0) > ($1.tokens ?? 0, $1.usd ?? 0) }
    }

    /// Kinds with the same name added together.
    static func added(_ rows: [Kind]) -> [Kind] {
        var order: [String] = []
        var sums: [String: (usd: Double?, calls: Int?, tokens: Int?)] = [:]
        for row in rows {
            if sums[row.kind] == nil { order.append(row.kind) }
            let was = sums[row.kind] ?? (nil, nil, nil)
            sums[row.kind] = (Self.plus(was.usd, row.usd), Self.plus(was.calls, row.calls), Self.plus(was.tokens, row.tokens))
        }
        return order.map { name in
            let sum = sums[name]!
            return Kind(kind: name, usd: sum.usd, calls: sum.calls, tokens: sum.tokens)
        }
    }

    /// Two counts added, nil only when both are.
    private static func plus<T: AdditiveArithmetic>(_ a: T?, _ b: T?) -> T? {
        if a == nil && b == nil { return nil }
        return (a ?? .zero) + (b ?? .zero)
    }

    /// Today's background spend in dollars, all kinds added up.
    public var todayUSD: Double { spentUsd ?? today.reduce(0) { $0 + ($1.usd ?? 0) } }
    /// The week's background spend in dollars.
    public var weekUSD: Double { days.reduce(0) { $0 + ($1.usd ?? 0) } }
    /// Today's tokens, nil when Jarvis counts none.
    public var todayTokens: Int? { today.contains { $0.tokens != nil } ? today.reduce(0) { $0 + ($1.tokens ?? 0) } : nil }
    /// The week's tokens, nil when Jarvis counts none.
    public var weekTokens: Int? { hasTokens ? days.reduce(0) { $0 + ($1.tokens ?? 0) } : nil }
    /// Today's Claude calls, nil when Jarvis counts none.
    public var todayCalls: Int? { today.contains { $0.calls != nil } ? today.reduce(0) { $0 + ($1.calls ?? 0) } : nil }
    /// The average day's spend this week, over the days in the list.
    public var dailyAverageUSD: Double { days.isEmpty ? 0 : weekUSD / Double(days.count) }

    /// The month at this week's pace: the daily average times 30.
    public var monthPaceUSD: Double { dailyAverageUSD * 30 }
    /// The day with the most spend this week, nil when nothing was spent.
    public var busiestDay: Day? {
        days.filter { ($0.usd ?? 0) > 0 }.max { ($0.usd ?? 0) < ($1.usd ?? 0) }
    }

    /// "$0.42", "$12.30".
    public static func dollars(_ usd: Double) -> String { String(format: "$%.2f", usd) }

    /// "Session", "Weekly".
    public static func limitName(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Resets 6:10 PM" today, "Resets Mon 9 AM" later; nil without a time.
    public static func resetWords(_ raw: String?, now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        guard let raw, let date = ISODate.parse(raw) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.timeZone = timeZone
        let onTheHour = calendar.component(.minute, from: date) == 0
        let time = onTheHour ? "h a" : "h:mm a"
        format.dateFormat = calendar.isDate(date, inSameDayAs: now) ? time : "EEE " + time
        return "Resets " + format.string(from: date)
    }

    /// "1.2M", "640K", "900".
    public static func tokenWords(_ tokens: Int) -> String {
        if tokens >= 1_000_000 { return String(format: "%.1fM", Double(tokens) / 1_000_000) }
        if tokens >= 1_000 { return "\(tokens / 1_000)K" }
        return "\(tokens)"
    }

    /// "Chat", "Nightly", "Start of day" from Jarvis's kind names.
    public static func kindName(_ kind: String) -> String {
        let words = kind.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// One letter for a day's bar: "M", "T"….
    public static func dayLetter(_ date: String) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyy-MM-dd"
        guard let day = format.date(from: date) else { return "" }
        format.dateFormat = "EEEEE"
        return format.string(from: day)
    }
}

/// One Claude project thread from the cloud digest.
public struct ClaudeThread: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    /// working, blocked, review_ready, done, failed or stopped.
    public let state: String
    public let lastActivityAt: String?

    /// "Working", "Needs you", "Review", "Done", "Failed", "Stopped".
    public var stateWord: String {
        switch state {
        case "working": return "Working"
        case "blocked": return "Needs you"
        case "review_ready": return "Review"
        case "done": return "Done"
        case "failed": return "Failed"
        default: return "Stopped"
        }
    }
}
