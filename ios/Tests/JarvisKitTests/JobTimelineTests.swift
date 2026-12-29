import XCTest
@testable import JarvisKit

/// The task details drawer's steps and times (Dylan 2026-11-30).
final class JobTimelineTests: XCTestCase {
    func testStepsDecodeAndTime() throws {
        let json = #"{"id":"j1","label":"Fix the build","state":"running","startedAt":"2026-11-30T18:00:00Z","steps":[{"text":"Read the logs","at":"2026-11-30T18:00:40Z"},{"text":"Patched config","at":"2026-11-30T18:05:00Z"},{"text":"Running tests","at":null}]}"#
        let task = try JSONDecoder().decode(RunningTask.self, from: Data(json.utf8))
        let rows = JobTimeline.rows(task.steps ?? [], startedAt: task.startedAt)
        XCTAssertEqual(rows.map(\.done), [true, true, false])
        XCTAssertEqual(rows.map(\.took), ["40 s", "4 min 20 s", nil])
        let old = try JSONDecoder().decode(RunningTask.self, from: Data(#"{"id":"j","label":"x","state":"running"}"#.utf8))
        XCTAssertNil(old.steps)
        let done = try JSONDecoder().decode(FinishedJob.self, from: Data(#"{"id":"f","label":"x","state":"live","finishedAt":"2026-11-30T18:09:00Z","startedAt":"2026-11-30T18:00:00Z"}"#.utf8))
        XCTAssertEqual(done.startedAt, "2026-11-30T18:00:00Z")
    }

    func testDurationWords() {
        XCTAssertEqual(JobTimeline.duration(12), "12 s")
        XCTAssertEqual(JobTimeline.duration(240), "4 min")
        XCTAssertEqual(JobTimeline.duration(250), "4 min 10 s")
        XCTAssertEqual(JobTimeline.duration(725), "12 min")
        XCTAssertEqual(JobTimeline.duration(3900), "1 h 5 min")
    }
}
