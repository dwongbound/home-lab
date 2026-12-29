// Focus and charging for Jarvis (Dylan, 2026-12-21: "Do 2, 3, and 4"),
// so he can hold heads-ups during a Focus and knows when the phone is
// low or on the charger.
//
// - Off until he turns on Settings → Focus and battery; turning it on asks
//   for Focus status.
// - Battery: plugged in or out, or the level moving into another 10 %
//   step, while the app runs (it runs often: Talk, location wakes, the
//   morning push) and on every return to the app.
// - Focus: iOS tells an app only whether some Focus is on, and only while
//   it runs, so it's read on each return to the app; "Set Jarvis Focus"
//   (App/AskJarvisIntent.swift) in a Focus automation sends the name the
//   moment it changes.
// - iPhone only.
import Foundation
import Intents
import UIKit
import JarvisKit

@MainActor
final class DeviceStatusSync: ObservableObject {
    static let shared = DeviceStatusSync()

    /// Settings → Focus and battery (off until he turns it on).
    static let enabledKey = "device.enabled"
    private static let lastBatteryKey = "device.lastBattery"
    private static let lastFocusKey = "device.lastFocus"

    private var watching = false

    static var available: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// At launch: listens for battery changes when it's on.
    func start() {
        guard Self.available, enabled, !watching else { return }
        watching = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        for name in [UIDevice.batteryStateDidChangeNotification, UIDevice.batteryLevelDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in await DeviceStatusSync.shared.refresh() }
            }
        }
    }

    /// The Settings switch: on asks for Focus status, then sends what's true now.
    func setEnabled(_ on: Bool) async {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        guard on else { return }
        start()
        if INFocusStatusCenter.default.authorizationStatus == .notDetermined {
            _ = await INFocusStatusCenter.default.requestAuthorization()
        }
        await refresh()
    }

    /// Reads battery and Focus; sends whichever changed since last sent.
    func refresh() async {
        guard Self.available, enabled else { return }
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        let battery = BatteryReading.from(level: device.batteryLevel, charging: charging)
        let sendBattery = battery.flatMap { $0.differs(from: Self.saved(BatteryReading.self, Self.lastBatteryKey)) ? $0 : nil }

        var sendFocus: FocusReading?
        if INFocusStatusCenter.default.authorizationStatus == .authorized,
           let focused = INFocusStatusCenter.default.focusStatus.isFocused {
            let last = Self.saved(FocusReading.self, Self.lastFocusKey)
            // Only on/off is known here; a name from the Shortcut stays.
            if last?.on != focused { sendFocus = FocusReading(on: focused, name: focused ? last?.name : nil) }
        }
        await send(focus: sendFocus, battery: sendBattery)
    }

    /// "Set Jarvis Focus" from a Focus automation: sent at once, with the name.
    func focusChanged(_ focus: FocusReading) async {
        guard Self.available, enabled else { return }
        await send(focus: focus, battery: nil)
    }

    private func send(focus: FocusReading?, battery: BatteryReading?) async {
        guard let body = DeviceReport.body(focus: focus, battery: battery, at: Date()) else { return }
        do {
            try await IntentClient.client.sendDevice(body)
        } catch {
            // Not saved, so the next change or return tries again.
            return
        }
        if let battery { Self.save(battery, Self.lastBatteryKey) }
        if let focus { Self.save(focus, Self.lastFocusKey) }
    }

    private static func saved<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}
