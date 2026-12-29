// Sends where the iPhone is to Jarvis (Dylan, 2026-12-21: "Can we start
// using the app for location tracking?"), for leave-by and drive-time
// heads-ups, arrive/leave playbooks and "where am I".
//
// - Off until he turns on Settings → Location. Turning it on asks While
//   Using first, then Always (iOS shows the second ask later on its own).
// - Battery-light: significant location changes (about every 500 m),
//   visits, and arrive/leave at his saved places (Home Assistant zones,
//   snapshot home.places). No continuous GPS, so no blue pill.
// - Each return to the app asks for one fresh fix when the last one is
//   older than 6 hours, so Jarvis gets at least one a day.
// - What can't be sent yet waits in a queue (the newest 500 fixes) and
//   goes on the next fix or return to the app, one post a minute at most.
// - Turning it off tells Jarvis ("stopped"), so he goes back to Home
//   Assistant until the next fix.
// - iPhone only.
//
// Never logs, prints or shows a coordinate.
import CoreLocation
import Foundation
import UIKit
import JarvisKit

@MainActor
final class LocationSync: NSObject, ObservableObject {
    static let shared = LocationSync()

    /// Settings → Location (off until he turns it on).
    static let enabledKey = "location.enabled"
    private static let queueKey = "location.queue"
    private static let lastSentKey = "location.lastSent"
    private static let lastFixKey = "location.lastFix"
    private static let askedAlwaysKey = "location.askedAlways"
    /// Region ids carry this in front of the place name, so ours are told
    /// apart from anything else the app might watch.
    private static let regionPrefix = "place:"
    /// A fresh fix on return to the app once the last is this old.
    private static let freshAfter: TimeInterval = 6 * 3600

    private let manager = CLLocationManager()
    private var queue: LocationQueue
    private var sending = false
    /// A send waiting for the one-a-minute gap to pass.
    private var flushWaiting = false
    /// When the last post went, so the next waits a minute (Jarvis's pace).
    private var lastPost: Date?

    /// When Jarvis last took a fix, for the Settings row.
    @Published private(set) var lastSent: Date?
    /// Why it isn't working, in words, or nil.
    @Published private(set) var problem: String?

    private override init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.queueKey),
           let saved = try? JSONDecoder().decode(LocationQueue.self, from: data) {
            queue = saved
        } else {
            queue = LocationQueue()
        }
        lastSent = defaults.object(forKey: Self.lastSentKey) as? Date
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// An iPhone: the iPad stays where it is.
    static var available: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Jarvis at the address in Settings; read here too, since iOS can wake
    /// the app for a location before any screen exists.
    private static var client: JarvisClient {
        let server = UserDefaults.standard.string(forKey: "jarvis.server") ?? ""
        return JarvisClient(base: URL(string: server.trimmingCharacters(in: .whitespaces)) ?? JarvisClient.defaultBase)
    }

    /// At every launch (a background one from a location wake included):
    /// picks the watching back up when it's on.
    func start() {
        guard Self.available, enabled else { return }
        begin()
    }

    /// The Settings switch.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            begin()
        } else {
            stopAll()
        }
    }

    /// Back in the app: a fresh fix when the last is old, then whatever waits.
    func refresh() async {
        guard Self.available, enabled, authorized else { return }
        let last = UserDefaults.standard.object(forKey: Self.lastFixKey) as? Date ?? .distantPast
        if Date().timeIntervalSince(last) > Self.freshAfter { manager.requestLocation() }
        await flush()
    }

    /// Watches his saved places for arrive and leave; called with each new
    /// snapshot. Only changes the regions when the places changed.
    func watch(_ places: [Place]?) {
        guard Self.available, enabled, authorized, let places,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        // iOS watches at most 20 regions per app.
        let wanted = Dictionary(places.prefix(20).map { (Self.regionPrefix + $0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let current = manager.monitoredRegions.filter { $0.identifier.hasPrefix(Self.regionPrefix) }
        var kept: Set<String> = []
        for region in current {
            if let circle = region as? CLCircularRegion, let place = wanted[region.identifier], same(circle, place) {
                kept.insert(region.identifier)
            } else {
                manager.stopMonitoring(for: region)
            }
        }
        for (id, place) in wanted where !kept.contains(id) {
            let center = CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon)
            let region = CLCircularRegion(center: center, radius: radius(of: place), identifier: id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
    }

    /// The radius iOS will watch: the place's own, within what iOS allows.
    private func radius(of place: Place) -> CLLocationDistance {
        min(place.radius, manager.maximumRegionMonitoringDistance)
    }

    /// A watched region still matches its place (to the metre, since iOS
    /// may round), so it isn't stopped and started again every snapshot.
    private func same(_ circle: CLCircularRegion, _ place: Place) -> Bool {
        let there = CLLocation(latitude: place.lat, longitude: place.lon)
        let watched = CLLocation(latitude: circle.center.latitude, longitude: circle.center.longitude)
        return watched.distance(from: there) < 1 && abs(circle.radius - radius(of: place)) < 1
    }

    // MARK: - Watching

    private var authorized: Bool {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return true
        default: return false
        }
    }

    /// Asks for permission as far as it's got, then starts watching.
    private func begin() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            askAlwaysOnce()
            startWatching()
        case .authorizedAlways:
            startWatching()
        case .denied, .restricted:
            problem = "Location is off for Jarvis. Open Settings, Jarvis, Location, and pick Always."
        @unknown default:
            break
        }
    }

    /// Always lets moves and arrivals reach Jarvis with the app closed.
    /// iOS lets an app ask this only once.
    private func askAlwaysOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.askedAlwaysKey) else { return }
        defaults.set(true, forKey: Self.askedAlwaysKey)
        manager.requestAlwaysAuthorization()
    }

    private func startWatching() {
        problem = manager.authorizationStatus == .authorizedWhenInUse
            ? "Only while the app is open. For moves and arrivals with it closed, open Settings, Jarvis, Location, and pick Always."
            : nil
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        manager.startMonitoringVisits()
        manager.requestLocation()
    }

    private func stopAll() {
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
        for region in manager.monitoredRegions where region.identifier.hasPrefix(Self.regionPrefix) {
            manager.stopMonitoring(for: region)
        }
        queue = LocationQueue()
        save()
        problem = nil
        // Tell Jarvis, so he stops trusting the last fix; after the
        // one-a-minute gap if a post just went.
        let wait = LocationQueue.wait(lastPost: lastPost, now: Date())
        Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            try? await Self.client.sendLocation(LocationStop.body(at: Date()))
        }
    }

    // MARK: - Sending

    /// Keeps a fix to send.
    private func add(_ location: CLLocation) {
        guard enabled else { return }
        queue.add(LocationFix(lat: location.coordinate.latitude, lon: location.coordinate.longitude,
                              accuracy: location.horizontalAccuracy, at: location.timestamp, speed: location.speed))
        UserDefaults.standard.set(location.timestamp, forKey: Self.lastFixKey)
        save()
    }

    /// Keeps an arrive or leave to send.
    private func add(_ event: LocationEvent) {
        guard enabled else { return }
        queue.add(event)
        save()
    }

    /// Sends everything that waits in one post, at most one a minute (a
    /// later call inside the minute sends when it's up); a failure keeps it
    /// all for next time. iOS gives a background wake a little time to
    /// finish this.
    func flush() async {
        guard enabled, !sending, !queue.isEmpty else { return }
        let wait = LocationQueue.wait(lastPost: lastPost, now: Date())
        if wait > 0 {
            sendLater(after: wait)
            return
        }
        guard let body = queue.body() else { return }
        sending = true
        lastPost = Date()
        let background = UIApplication.shared.beginBackgroundTask(withName: "location")
        defer {
            sending = false
            UIApplication.shared.endBackgroundTask(background)
        }
        let sendingNow = queue
        do {
            try await Self.client.sendLocation(body)
        } catch {
            // Kept for next time; nothing about where he is goes in a log.
            return
        }
        // Anything that came in while this was sending stays for next time.
        queue = queue.dropping(sendingNow)
        save()
        lastSent = Date()
        UserDefaults.standard.set(lastSent, forKey: Self.lastSentKey)
    }

    /// One send once the minute is up; more fixes meanwhile ride along.
    private func sendLater(after wait: TimeInterval) {
        guard !flushWaiting else { return }
        flushWaiting = true
        Task {
            try? await Task.sleep(for: .seconds(wait))
            flushWaiting = false
            await flush()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(queue) {
            UserDefaults.standard.set(data, forKey: Self.queueKey)
        }
    }

    /// The place name back from one of our region ids.
    private static func place(of region: CLRegion) -> String? {
        guard region.identifier.hasPrefix(regionPrefix) else { return nil }
        return String(region.identifier.dropFirst(regionPrefix.count))
    }
}

extension LocationSync: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.enabled else { return }
            self.begin()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations { self.add(location) }
            await self.flush()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        // A visit is where he stopped for a while; its own fix, stamped with
        // when he left (or arrived, while he's still there).
        let left = visit.departureDate != .distantFuture
        let at = left ? visit.departureDate : visit.arrivalDate
        let location = CLLocation(coordinate: visit.coordinate, altitude: 0, horizontalAccuracy: visit.horizontalAccuracy,
                                  verticalAccuracy: -1, timestamp: at)
        Task { @MainActor in
            self.add(location)
            await self.flush()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in
            guard let place = Self.place(of: region) else { return }
            self.add(LocationEvent(type: .arrive, place: place, at: Date()))
            await self.flush()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in
            guard let place = Self.place(of: region) else { return }
            self.add(LocationEvent(type: .leave, place: place, at: Date()))
            await self.flush()
        }
    }

    /// A one-off fix that failed (no signal); the next move or return tries again.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
