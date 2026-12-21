// Where the iPhone is, for Jarvis (Dylan, 2026-12-21: "Can we start using
// the app for location tracking?"). The pure part: one fix, the queue that
// holds fixes while Jarvis can't be reached, and the body the page server's
// POST /api/jarvis/location takes. App/LocationSync.swift does the rest.
//
// Coordinates are never logged, printed or shown.
import Foundation

/// One place on the phone's map: where it was, how sure, when.
public struct LocationFix: Codable, Sendable, Equatable {
    public let lat: Double
    public let lon: Double
    /// Metres either way.
    public let accuracy: Double?
    /// ISO 8601, with the time zone.
    public let at: String
    /// Metres a second, when the phone knows it.
    public let speed: Double?
    /// "automotive" when the speed says driving; nil otherwise.
    public let activity: String?

    public init(lat: Double, lon: Double, accuracy: Double?, at: Date, speed: Double?) {
        self.lat = lat
        self.lon = lon
        self.accuracy = accuracy.flatMap { $0 >= 0 ? $0 : nil }
        self.at = LocationFix.stamp(at)
        // A negative speed means the phone doesn't know it.
        let known = speed.flatMap { $0 >= 0 ? $0 : nil }
        self.speed = known
        self.activity = LocationFix.activity(speed: known)
    }

    /// Faster than about 25 km/h is in a car: nobody walks or runs that fast.
    public static let drivingSpeed = 7.0

    /// "automotive" above the driving speed, else nothing (walking and
    /// standing still look the same from speed alone).
    static func activity(speed: Double?) -> String? {
        guard let speed, speed >= drivingSpeed else { return nil }
        return "automotive"
    }

    /// The time as Jarvis reads it: ISO 8601 with seconds and offset.
    static func stamp(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = .current
        return f.string(from: date)
    }

    /// The fix as JSON, leaving out what isn't known.
    var json: [String: Any] {
        var out: [String: Any] = ["lat": lat, "lon": lon, "at": at]
        if let accuracy { out["accuracy"] = accuracy }
        if let speed { out["speed"] = speed }
        if let activity { out["activity"] = activity }
        return out
    }
}

/// Walking into or out of one of his saved places.
public struct LocationEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case arrive, leave }
    public let type: Kind
    /// The place's name, lowercased, as Jarvis's playbooks know it ("home").
    public let place: String
    public let at: String

    public init(type: Kind, place: String, at: Date) {
        self.type = type
        self.place = place.lowercased()
        self.at = LocationFix.stamp(at)
    }

    var json: [String: Any] { ["type": type.rawValue, "place": place, "at": at] }
}

/// What waits to be sent: fixes, newest last, and arrive/leave events.
public struct LocationQueue: Codable, Sendable, Equatable {
    /// The server takes up to 500 fixes at once; older ones drop first.
    public static let maxFixes = 500
    /// Events are few; keep the last 20.
    public static let maxEvents = 20

    public private(set) var fixes: [LocationFix] = []
    public private(set) var events: [LocationEvent] = []

    public init() {}

    public var isEmpty: Bool { fixes.isEmpty && events.isEmpty }

    /// Adds a fix, dropping the oldest past the cap.
    public mutating func add(_ fix: LocationFix) {
        fixes.append(fix)
        if fixes.count > Self.maxFixes { fixes.removeFirst(fixes.count - Self.maxFixes) }
    }

    /// Adds an arrive or leave, dropping the oldest past the cap.
    public mutating func add(_ event: LocationEvent) {
        events.append(event)
        if events.count > Self.maxEvents { events.removeFirst(events.count - Self.maxEvents) }
    }

    /// This queue without what `sent` held: what came in while sending stays.
    public func dropping(_ sent: LocationQueue) -> LocationQueue {
        var out = LocationQueue()
        out.fixes = fixes.filter { !sent.fixes.contains($0) }
        out.events = events.filter { !sent.events.contains($0) }
        return out
    }

    /// The one body to send: every fix and every event (the server takes
    /// up to 500 of each), or nil when nothing waits.
    public func body() -> [String: Any]? {
        if isEmpty { return nil }
        var out: [String: Any] = [:]
        if !fixes.isEmpty { out["fixes"] = fixes.map(\.json) }
        if !events.isEmpty { out["events"] = events.map(\.json) }
        return out
    }

    /// Jarvis takes at most one post a minute; the rest waits and batches.
    public static let minGap: TimeInterval = 60

    /// Seconds still to wait before the next post may go (0 = now).
    public static func wait(lastPost: Date?, now: Date) -> TimeInterval {
        guard let lastPost else { return 0 }
        return max(0, minGap - now.timeIntervalSince(lastPost))
    }
}

/// Turning Location off: Jarvis goes back to Home Assistant until the next fix.
public enum LocationStop {
    public static func body(at: Date) -> [String: Any] {
        ["stopped": ["at": LocationFix.stamp(at)]]
    }
}

/// A saved place to watch for arrive and leave (Home Assistant's zones,
/// snapshot home.places).
public struct Place: Decodable, Sendable, Equatable {
    public let name: String
    public let lat: Double
    public let lon: Double
    /// Metres.
    public let radius: Double
}
