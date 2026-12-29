import XCTest
@testable import JarvisKit

final class LocationTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_798_000_000)

    /// Unknown accuracy and speed (negative on iOS) are left out; driving
    /// speed reads as automotive.
    func testFixJson() {
        let still = LocationFix(lat: 1, lon: 2, accuracy: -1, at: noon, speed: -1)
        XCTAssertNil(still.json["accuracy"])
        XCTAssertNil(still.json["speed"])
        XCTAssertNil(still.json["activity"])
        let driving = LocationFix(lat: 1, lon: 2, accuracy: 10, at: noon, speed: 20)
        XCTAssertEqual(driving.json["activity"] as? String, "automotive")
        XCTAssertEqual(driving.json["accuracy"] as? Double, 10)
        let walking = LocationFix(lat: 1, lon: 2, accuracy: 10, at: noon, speed: 1.4)
        XCTAssertNil(walking.activity)
        XCTAssertTrue(driving.at.contains("T"))
    }

    /// The queue keeps the newest 500 fixes.
    func testQueueCap() {
        var queue = LocationQueue()
        for i in 0..<(LocationQueue.maxFixes + 5) {
            queue.add(LocationFix(lat: Double(i), lon: 0, accuracy: nil, at: noon, speed: nil))
        }
        XCTAssertEqual(queue.fixes.count, LocationQueue.maxFixes)
        XCTAssertEqual(queue.fixes.first?.lat, 5)
    }

    /// One body carries every fix and every event.
    func testBody() {
        var queue = LocationQueue()
        XCTAssertNil(queue.body())
        queue.add(LocationFix(lat: 1, lon: 2, accuracy: 5, at: noon, speed: nil))
        queue.add(LocationEvent(type: .leave, place: "Home", at: noon))
        queue.add(LocationEvent(type: .arrive, place: "home", at: noon))
        let body = queue.body()
        XCTAssertEqual((body?["fixes"] as? [[String: Any]])?.count, 1)
        let events = body?["events"] as? [[String: Any]]
        XCTAssertEqual(events?.map { $0["type"] as? String }, ["leave", "arrive"])
        XCTAssertEqual(events?.first?["place"] as? String, "home")
        XCTAssertNotNil((LocationStop.body(at: noon)["stopped"] as? [String: Any])?["at"])
    }

    /// At most one post a minute.
    func testWait() {
        XCTAssertEqual(LocationQueue.wait(lastPost: nil, now: noon), 0)
        XCTAssertEqual(LocationQueue.wait(lastPost: noon.addingTimeInterval(-20), now: noon), 40, accuracy: 0.01)
        XCTAssertEqual(LocationQueue.wait(lastPost: noon.addingTimeInterval(-90), now: noon), 0)
    }

    /// Saved places come in with the snapshot's home section.
    func testPlacesDecode() throws {
        let json = #"{"devices":[],"places":[{"name":"home","lat":1.5,"lon":2.5,"radius":150}]}"#
        let home = try JSONDecoder().decode(Home.self, from: Data(json.utf8))
        XCTAssertEqual(home.places, [Place(name: "home", lat: 1.5, lon: 2.5, radius: 150)])
    }

    /// After sending, only what arrived meanwhile is left.
    func testDropping() {
        var queue = LocationQueue()
        queue.add(LocationFix(lat: 1, lon: 1, accuracy: nil, at: noon, speed: nil))
        let sent = queue
        queue.add(LocationFix(lat: 2, lon: 2, accuracy: nil, at: noon, speed: nil))
        queue.add(LocationEvent(type: .arrive, place: "home", at: noon))
        let left = queue.dropping(sent)
        XCTAssertEqual(left.fixes.map(\.lat), [2])
        XCTAssertEqual(left.events.count, 1)
    }
}
