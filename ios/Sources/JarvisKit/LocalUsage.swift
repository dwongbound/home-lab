// What Jarvis's local model did, from snapshot `localUsage` (Jarvis GET
// /local/usage): calls and tokens per day and per kind of work, and how fast
// it writes. No dollars: it runs on the PC. The Ornith side of the app's
// Usage screen (Dylan 2026-12-01: "add a toggle between claude and ornith").
import Foundation

public struct LocalUsage: Decodable, Sendable, Equatable {
    /// One kind of work today ("lookout", "memory"…).
    public struct Kind: Decodable, Sendable, Equatable, Identifiable {
        public let kind: String
        public let calls: Int
        public let tokens: Int?
        /// What these calls would have cost on Claude at API prices; nil when unknown.
        public var savedUsd: Double? = nil
        public var id: String { kind }
    }

    /// One of the last seven days, oldest first.
    public struct Day: Decodable, Sendable, Equatable, Identifiable {
        public let date: String
        public let calls: Int
        public let tokens: Int?
        /// What that day's calls would have cost on Claude at API prices; nil when unknown.
        public var savedUsd: Double? = nil
        /// That day's calls by kind of work; nil from an older Jarvis.
        public var kinds: [Kind]? = nil
        public var id: String { date }
    }

    /// The raw model name, "ornith-1.5:9b".
    public let model: String?
    /// How fast it writes, tokens a second, nil when Jarvis doesn't say.
    public let tokensPerSec: Double?
    public let today: [Kind]
    public let days: [Day]

    enum CodingKeys: String, CodingKey { case model, tokensPerSec, today, days }

    /// Lists that won't decode read as empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? nil
        tokensPerSec = (try? c.decodeIfPresent(Double.self, forKey: .tokensPerSec)) ?? nil
        today = ((try? c.decodeIfPresent([Kind].self, forKey: .today)) ?? nil) ?? []
        days = ((try? c.decodeIfPresent([Day].self, forKey: .days)) ?? nil) ?? []
    }

    /// True when any day has a token count, so the bars show tokens; else calls.
    public var hasTokens: Bool { days.contains { $0.tokens != nil } }
    /// Today's calls, all kinds added up.
    public var todayCalls: Int { today.reduce(0) { $0 + $1.calls } }
    /// Today's tokens, nil when Jarvis counts none.
    public var todayTokens: Int? { today.contains { $0.tokens != nil } ? today.reduce(0) { $0 + ($1.tokens ?? 0) } : nil }
    /// The week's calls.
    public var weekCalls: Int { days.reduce(0) { $0 + $1.calls } }
    /// The week's tokens, nil when Jarvis counts none.
    public var weekTokens: Int? { hasTokens ? days.reduce(0) { $0 + ($1.tokens ?? 0) } : nil }

    /// What running Ornith instead of Claude saved today, at API prices
    /// (Dylan 2026-12-01: "how much im saving for having ornith locally");
    /// nil until Jarvis prices it.
    public var todaySavedUSD: Double? {
        today.contains { $0.savedUsd != nil } ? today.reduce(0) { $0 + ($1.savedUsd ?? 0) } : nil
    }
    /// The same over the week; nil until Jarvis prices it.
    public var weekSavedUSD: Double? {
        days.contains { $0.savedUsd != nil } ? days.reduce(0) { $0 + ($1.savedUsd ?? 0) } : nil
    }

    /// The kinds for the picked day, or the whole week when none is picked,
    /// most first (as ClaudeUsage.kinds(on:)); today's while Jarvis doesn't
    /// break days down, nil for a past day he hasn't.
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
            var order: [String] = []
            var sums: [String: Kind] = [:]
            for row in days.flatMap({ $0.kinds ?? [] }) {
                guard let was = sums[row.kind] else {
                    order.append(row.kind)
                    sums[row.kind] = row
                    continue
                }
                var tokens: Int? = nil
                if was.tokens != nil || row.tokens != nil { tokens = (was.tokens ?? 0) + (row.tokens ?? 0) }
                var saved: Double? = nil
                if was.savedUsd != nil || row.savedUsd != nil { saved = (was.savedUsd ?? 0) + (row.savedUsd ?? 0) }
                sums[row.kind] = Kind(kind: row.kind, calls: was.calls + row.calls, tokens: tokens, savedUsd: saved)
            }
            rows = order.map { sums[$0]! }
        } else {
            rows = today
        }
        return rows.sorted { ($0.tokens ?? 0, $0.calls) > ($1.tokens ?? 0, $1.calls) }
    }

    /// "Ornith" from "ornith-1.5:9b"; "Ornith" when Jarvis doesn't say.
    public var name: String { ModelWording.gpuName(model ?? "ornith") }

    /// True for a raw model name that is a local one (Ornith), not Claude.
    public static func isLocal(_ model: String?) -> Bool {
        guard let model = model?.lowercased(), !model.isEmpty else { return false }
        return !model.contains("claude") && !model.contains("opus") && !model.contains("sonnet") && !model.contains("haiku") && !model.contains("fable")
    }
}
