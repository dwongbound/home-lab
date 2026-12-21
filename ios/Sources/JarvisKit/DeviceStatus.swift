// Focus and charging for Jarvis (Dylan, 2026-12-21: "Do 2, 3, and 4"):
// whether a Focus is on (and which, when a Shortcut says), and the
// battery's level and charging, sent when they change. Pure rules here;
// App/DeviceStatusSync.swift reads the phone and sends.
import Foundation

/// The battery as the phone reports it.
public struct BatteryReading: Codable, Equatable, Sendable {
    /// 0 to 100.
    public let level: Int
    public let charging: Bool

    public init(level: Int, charging: Bool) {
        self.level = max(0, min(100, level))
        self.charging = charging
    }

    /// From UIDevice: level 0...1 (or -1 unknown), state charging/full.
    /// Nil when the phone doesn't know (the simulator).
    public static func from(level: Float, charging: Bool) -> BatteryReading? {
        guard level >= 0 else { return nil }
        return BatteryReading(level: Int((level * 100).rounded()), charging: charging)
    }

    /// Worth telling Jarvis: plugged in or out, or the level moved into
    /// another 10 % step (so a slow drain isn't a post every percent).
    public func differs(from old: BatteryReading?) -> Bool {
        guard let old else { return true }
        return old.charging != charging || old.level / 10 != level / 10
    }
}

/// A Focus as reported: on or off, with the name when known (iOS tells the
/// app only yes or no; a Focus automation running "Set Jarvis Focus" names it).
public struct FocusReading: Codable, Equatable, Sendable {
    public let on: Bool
    public let name: String?

    public init(on: Bool, name: String?) {
        self.on = on
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }
}

public enum DeviceReport {
    /// The body for POST /api/jarvis/device: either part or both, each with its time.
    public static func body(focus: FocusReading?, battery: BatteryReading?, at: Date) -> [String: Any]? {
        if focus == nil && battery == nil { return nil }
        let stamp = LocationFix.stamp(at)
        var out: [String: Any] = [:]
        if let focus {
            var part: [String: Any] = ["on": focus.on, "at": stamp]
            if let name = focus.name { part["name"] = name }
            out["focus"] = part
        }
        if let battery {
            out["battery"] = ["level": battery.level, "charging": battery.charging, "at": stamp]
        }
        return out
    }
}
